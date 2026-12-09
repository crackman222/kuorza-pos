import { useEffect, useMemo, useState } from 'react'
import { PaymentMethodSelector } from './PaymentMethodSelector'
import { Icon } from './Icon'
import { CameraCapture } from './CameraCapture'
import { getActiveServices, isPromoLine, paymentNeedsProof } from '../api'
import { hasPromo } from '../lib/servicePrice'
import { isCameraSupported } from '../lib/camera'
import { formatRupiah } from '../lib/format'
import { useLanguage } from '../context/useLanguage'

// Recording a payment so the ticket can be closed. Cash is confirmed as is;
// QRIS and transfer need a camera photo of the payment confirmation screen
// before the confirm button unlocks — see isPaymentVerified() in
// api/treatments.js. Camera only, same as the wash proof: no file picker.
//
// proofOnly: the payment is already recorded (method fixed) and only the
// proof photo is missing — skips the method step.
//
// items: the ticket's lines. When given (and not proofOnly), a Promo checkbox
// appears if any service line has a current promo — promo is decided here, at
// payment, and the database re-prices the ticket (migration 027). Ticking it
// needs the promo eligibility photo unless the ticket already has one
// (hasPromoProof). Shows the total as it will be charged.
// onConfirm({ paymentMethod, proofFile, priceMode, promoProofFile }) —
// proofFile is null for cash; priceMode is null when there are no items.
export function PaymentModal({
  total,
  items,
  hasPromoProof = false,
  busy,
  error,
  proofOnly = false,
  initialMethod = 'cash',
  onConfirm,
  onCancel,
}) {
  const { t } = useLanguage()
  const [services, setServices] = useState([])
  const [usePromo, setUsePromo] = useState(() => (items ?? []).some(isPromoLine))
  const [promoFile, setPromoFile] = useState(null)
  const [promoCameraOpen, setPromoCameraOpen] = useState(false)
  const [method, setMethod] = useState(initialMethod)
  const [proofFile, setProofFile] = useState(null)
  const [cameraOpen, setCameraOpen] = useState(false)
  const [cameraError, setCameraError] = useState('')
  const needsProof = proofOnly || paymentNeedsProof(method)

  const pricing = !proofOnly && Array.isArray(items)
  useEffect(() => {
    if (pricing) getActiveServices().then(setServices).catch(() => {})
  }, [pricing])

  // What promo would take off (normal - promo per unit) versus what the lines
  // already have taken off. total + alreadySaved is the normal-price total.
  const { promoSaving, alreadySaved } = useMemo(() => {
    let saving = 0
    let saved = 0
    for (const item of pricing ? items : []) {
      if (item.shelf_item_id != null || item.normal_unit_price == null) continue
      const qty = Number(item.quantity ?? 1)
      const normal = Number(item.normal_unit_price)
      saved += (normal - Number(item.unit_price)) * qty
      const service = services.find((s) => s.name === item.service_name)
      if (service && hasPromo(service) && Number(service.promo_price) < normal) {
        saving += (normal - Number(service.promo_price)) * qty
      }
    }
    return { promoSaving: saving, alreadySaved: saved }
  }, [pricing, items, services])
  const promoAvailable = pricing && promoSaving > 0
  const promoOn = promoAvailable && usePromo
  const shownTotal = pricing ? Number(total) + alreadySaved - (promoOn ? promoSaving : 0) : total
  const needsPromoPhoto = promoOn && !hasPromoProof

  const promoUrl = useMemo(() => (promoFile ? URL.createObjectURL(promoFile) : ''), [promoFile])
  useEffect(() => () => promoUrl && URL.revokeObjectURL(promoUrl), [promoUrl])

  // Preview of the shot; revoked when replaced or when the modal closes.
  const proofUrl = useMemo(() => (proofFile ? URL.createObjectURL(proofFile) : ''), [proofFile])
  useEffect(() => () => proofUrl && URL.revokeObjectURL(proofUrl), [proofUrl])

  useEffect(() => {
    function handleKeyDown(e) {
      if (e.key === 'Escape' && !busy && !cameraOpen && !promoCameraOpen) onCancel()
    }
    window.addEventListener('keydown', handleKeyDown)
    return () => window.removeEventListener('keydown', handleKeyDown)
  }, [busy, cameraOpen, promoCameraOpen, onCancel])

  function openCamera(open = setCameraOpen) {
    if (!isCameraSupported()) {
      setCameraError('Kamera tidak tersedia di browser ini — buka aplikasi lewat https')
      return
    }
    setCameraError('')
    open(true)
  }

  function changeMethod(next) {
    setMethod(next)
    // A photo of a QRIS screen isn't proof of a transfer, and cash needs none.
    setProofFile(null)
  }

  const canConfirm = !busy && (!needsProof || proofFile) && (!needsPromoPhoto || promoFile)

  return (
    <div className="start-modal-overlay" onClick={busy ? undefined : onCancel}>
      <div
        className="start-modal payment-modal"
        role="dialog"
        aria-modal="true"
        aria-labelledby="payment-modal-title"
        onClick={(e) => e.stopPropagation()}
      >
        <h2 id="payment-modal-title" className="start-modal-title">
          {proofOnly ? t('Foto Bukti Pembayaran') : t('Verifikasi Pembayaran')}
        </h2>
        <div className="payment-modal-total">
          <span>{t('Total')}</span>
          <span>{formatRupiah(shownTotal)}</span>
        </div>

        {promoAvailable && (
          <div className="transaksi-promo-row">
            <label className="transaksi-promo-check">
              <input
                type="checkbox"
                checked={usePromo}
                onChange={(e) => {
                  setUsePromo(e.target.checked)
                  setPromoFile(null)
                }}
                disabled={busy}
              />
              {t('Promo')}
            </label>
            {promoOn && <span className="transaksi-promo-saving">-{formatRupiah(promoSaving)}</span>}
          </div>
        )}
        {needsPromoPhoto && (
          <div className="payment-modal-proof">
            <p className="start-modal-hint">{t('Foto bukti pelanggan berhak mendapat promo.')}</p>
            {promoUrl && <img src={promoUrl} alt={t('Bukti promo')} className="payment-modal-proof-img" />}
            <button type="button" className="btn-secondary" onClick={() => openCamera(setPromoCameraOpen)} disabled={busy}>
              📷 {promoFile ? t('Ulangi Foto') : t('Foto Bukti Promo')}
            </button>
          </div>
        )}

        {!proofOnly && (
          <>
            <p className="start-modal-hint">{t('Pilih metode pembayaran yang diterima.')}</p>
            <PaymentMethodSelector value={method} onChange={changeMethod} />
          </>
        )}

        {needsProof ? (
          <div className="payment-modal-proof">
            <p className="start-modal-hint">
              {method === 'transfer'
                ? t('Foto layar bukti pembayaran transfer dari pelanggan.')
                : t('Foto layar bukti pembayaran QRIS dari pelanggan.')}
            </p>
            {proofUrl && <img src={proofUrl} alt={t('Bukti pembayaran')} className="payment-modal-proof-img" />}
            <button type="button" className="btn-secondary" onClick={() => openCamera()} disabled={busy}>
              <Icon name="camera" /> {proofFile ? t('Ulangi Foto') : t('Ambil Foto Bukti')}
            </button>
          </div>
        ) : (
          <p className="start-modal-hint">{t('Pastikan uang tunai sudah diterima sebelum konfirmasi.')}</p>
        )}

        {(cameraError || error) && <p className="form-error">{t(cameraError || error)}</p>}

        <div className="start-modal-actions">
          <button type="button" className="btn-secondary" onClick={onCancel} disabled={busy}>
            {t('Batal')}
          </button>
          <button
            type="button"
            className="btn-primary"
            onClick={() => onConfirm({
                paymentMethod: method,
                proofFile: needsProof ? proofFile : null,
                priceMode: pricing ? (promoOn ? 'promo' : 'normal') : null,
                promoProofFile: needsPromoPhoto ? promoFile : null,
              })}
            disabled={!canConfirm}
          >
            {busy ? t('Menyimpan...') : t('Konfirmasi')}
          </button>
        </div>
      </div>

      {promoCameraOpen && (
        <span onClick={(e) => e.stopPropagation()}>
          <CameraCapture
            onCapture={(file) => {
              setPromoCameraOpen(false)
              setPromoFile(file)
            }}
            onClose={() => setPromoCameraOpen(false)}
          />
        </span>
      )}
      {cameraOpen && (
        <span onClick={(e) => e.stopPropagation()}>
          <CameraCapture
            onCapture={(file) => {
              setCameraOpen(false)
              setProofFile(file)
            }}
            onClose={() => setCameraOpen(false)}
          />
        </span>
      )}
    </div>
  )
}
