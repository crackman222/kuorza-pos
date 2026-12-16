import { useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { useLanguage } from '../context/useLanguage'
import { startCameraStream, stopCameraStream, captureFrame, describeCameraError } from '../lib/camera'

// Full-screen camera sheet: live preview -> shutter -> review the shot ->
// either keep it (onCapture receives a File) or retake. Camera only — there
// is no "pick a file" escape hatch, so wash proof is always a live photo. A
// camera failure (permission denied, prompt dismissed, no camera) shows its
// reason with a retry; the sheet closes via onClose.
//
// Rendered into document.body through a portal. Callers mount it deep inside
// queue cards and table rows, and a position: fixed sheet inside those is at
// the mercy of their styles — a hovered overdue row's `filter`, a card's
// entry animation or `overflow: hidden` all turn it from full-screen into a
// box clipped inside the row. React events still bubble through the portal
// to those ancestors, so clicks and keys are stopped at the sheet: the row
// and the card navigate on click / Enter.
export function CameraCapture({ title, onCapture, onClose }) {
  const { t } = useLanguage()
  const videoRef = useRef(null)
  const streamRef = useRef(null)
  const [error, setError] = useState('')
  const [ready, setReady] = useState(false)
  // Bumped by "Coba Lagi" to ask for the camera again after a failure — a
  // dismissed permission prompt can be shown again, a blocked one can be
  // unblocked in the browser's site settings without leaving the sheet.
  const [attempt, setAttempt] = useState(0)
  // { file, url } — the object URL is created alongside the file and revoked
  // whenever it's replaced or the sheet goes away, so retaking repeatedly
  // doesn't leak one URL per shot.
  const [shot, setShot] = useState(null)
  const shotUrlRef = useRef('')
  const [busy, setBusy] = useState(false)

  function replaceShot(file) {
    if (shotUrlRef.current) URL.revokeObjectURL(shotUrlRef.current)
    shotUrlRef.current = file ? URL.createObjectURL(file) : ''
    setShot(file ? { file, url: shotUrlRef.current } : null)
  }

  useEffect(() => {
    let cancelled = false

    startCameraStream()
      .then((stream) => {
        // The sheet can be closed before the permission prompt resolves —
        // without this the stream stays live and the camera light stays on.
        if (cancelled) {
          stopCameraStream(stream)
          return
        }
        streamRef.current = stream
        if (videoRef.current) {
          videoRef.current.srcObject = stream
          videoRef.current.play().catch(() => {})
        }
        setReady(true)
      })
      .catch((err) => {
        if (cancelled) return
        console.error('Gagal membuka kamera:', err)
        setError(describeCameraError(err))
      })

    return () => {
      cancelled = true
      stopCameraStream(streamRef.current)
      streamRef.current = null
    }
  }, [attempt])

  // The last shot's preview URL goes when the sheet does.
  useEffect(
    () => () => {
      if (shotUrlRef.current) URL.revokeObjectURL(shotUrlRef.current)
      shotUrlRef.current = ''
    },
    []
  )

  // Escape backs out like Batal. Stopped here so it doesn't also close the
  // payment modal the sheet may be sitting on.
  useEffect(() => {
    function handleKeyDown(e) {
      if (e.key !== 'Escape') return
      e.stopPropagation()
      onClose()
    }
    window.addEventListener('keydown', handleKeyDown, true)
    return () => window.removeEventListener('keydown', handleKeyDown, true)
  }, [onClose])

  async function handleShutter() {
    setBusy(true)
    setError('')
    try {
      replaceShot(await captureFrame(videoRef.current))
    } catch (err) {
      setError(err.message || 'Gagal mengambil foto')
    } finally {
      setBusy(false)
    }
  }

  function handleUse() {
    stopCameraStream(streamRef.current)
    streamRef.current = null
    onCapture(shot.file)
  }

  // The camera never came up — nothing to shoot, so the main button retries.
  const failed = Boolean(error) && !ready

  return createPortal(
    <div
      className="camera-sheet"
      role="dialog"
      aria-modal="true"
      aria-label={t('Ambil foto')}
      onClick={(e) => e.stopPropagation()}
      onKeyDown={(e) => e.stopPropagation()}
    >
      {title && <p className="camera-title">{t(title)}</p>}
      <div className="camera-stage">
        {shot && <img src={shot.url} alt={t('Hasil foto')} className="camera-preview" />}
        {/* Stays mounted while a shot is under review: unmounting it dropped
            the stream, so Ulangi came back to a black, unusable preview. */}
        <video
          ref={videoRef}
          className="camera-preview"
          autoPlay
          playsInline
          muted
          hidden={Boolean(shot) || !ready}
        />
        {!ready && !error && !shot && <p className="camera-hint">{t('Membuka kamera...')}</p>}
        {failed && <p className="camera-error camera-error-stage">{t(error)}</p>}
      </div>

      {error && !failed && <p className="camera-error">{t(error)}</p>}

      <div className="camera-actions">
        <button type="button" className="btn-secondary" onClick={onClose}>
          {t('Batal')}
        </button>
        {failed ? (
          <button type="button" className="btn-primary" onClick={() => {
              // `ready` is already false — the camera never came up.
              setError('')
              setAttempt((n) => n + 1)
            }}>
            {t('Coba Lagi')}
          </button>
        ) : shot ? (
          <>
            <button
              type="button"
              className="btn-secondary"
              onClick={() => {
                replaceShot(null)
                videoRef.current?.play().catch(() => {})
              }}
            >
              {t('Ulangi')}
            </button>
            <button type="button" className="btn-primary" onClick={handleUse}>
              {t('Pakai Foto')}
            </button>
          </>
        ) : (
          <button
            type="button"
            className="btn-primary"
            onClick={handleShutter}
            disabled={!ready || busy}
          >
            {t('Ambil Foto')}
          </button>
        )}
      </div>
    </div>,
    document.body
  )
}
