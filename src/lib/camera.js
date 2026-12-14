// Live camera capture for photo uploads, driven in-page via getUserMedia.
// Wash proof is camera-only (no file picker), so this is the one capture path.
//
// navigator.mediaDevices only exists on a secure origin (https or localhost),
// so on a plain-http origin this reports unsupported and the caller shows an
// error instead of opening the camera.
export function isCameraSupported() {
  return typeof navigator !== 'undefined' && Boolean(navigator.mediaDevices?.getUserMedia)
}

// Prefer the rear camera — staff are photographing a vehicle, not themselves.
// facingMode is a hint, not a guarantee: a laptop with only a front camera
// still resolves, it just returns that one.
export async function startCameraStream() {
  return navigator.mediaDevices.getUserMedia({
    video: { facingMode: { ideal: 'environment' } },
    audio: false,
  })
}

export function stopCameraStream(stream) {
  if (!stream) return
  for (const track of stream.getTracks()) track.stop()
}

// Longest side of a captured photo. Plenty for proof, and a phone's 4K frame
// scaled to this is ~6x fewer pixels — smaller upload, smaller file after
// Tinify (which keeps dimensions), less storage per ticket.
const MAX_PHOTO_EDGE = 1600

// Grabs the current video frame as a JPEG File, scaled down to MAX_PHOTO_EDGE.
// Final compression still happens server-side via Tinify.
export function captureFrame(video, filename = 'kamera.jpg') {
  if (!video.videoWidth || !video.videoHeight) throw new Error('Kamera belum siap')
  const scale = Math.min(1, MAX_PHOTO_EDGE / Math.max(video.videoWidth, video.videoHeight))
  const width = Math.round(video.videoWidth * scale)
  const height = Math.round(video.videoHeight * scale)

  const canvas = document.createElement('canvas')
  canvas.width = width
  canvas.height = height
  canvas.getContext('2d').drawImage(video, 0, 0, width, height)

  return new Promise((resolve, reject) => {
    canvas.toBlob(
      (blob) => {
        if (!blob) {
          reject(new Error('Gagal mengambil foto'))
          return
        }
        resolve(new File([blob], filename, { type: 'image/jpeg' }))
      },
      'image/jpeg',
      0.85
    )
  })
}

// getUserMedia rejects with a handful of well-known DOMException names; map the
// ones staff can actually act on to Indonesian, since the browser's own message
// is English and often cryptic.
export function describeCameraError(err) {
  switch (err?.name) {
    case 'NotAllowedError':
    case 'SecurityError':
      return 'Akses kamera ditolak — izinkan kamera di pengaturan browser'
    case 'NotFoundError':
    case 'OverconstrainedError':
      return 'Kamera tidak ditemukan di perangkat ini'
    case 'NotReadableError':
      return 'Kamera sedang dipakai aplikasi lain'
    default:
      return err?.message || 'Gagal membuka kamera'
  }
}
