import { useCallback, useEffect, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import {
  getTreatmentDetail,
  closeTreatment,
  voidTreatment,
  startProcessing,
  markSelesai,
  hasRequiredStaff,
  recordVerifiedPayment,
  uploadPaymentProofPhoto,
  isPaymentVerified,
  assignWashStaff,
  assignQcStaff,
  getWashProofPhotos,
  uploadWashProofPhoto,
  deleteWashProofPhoto,
  MAX_WASH_PHOTOS,
  getWashProofSignedUrl,
  getPromoProofPhoto,
  uploadPromoProofPhoto,
  needsPromoProof,
  isPromoLine,
} from '../api'
import { useWashProofUpload } from '../components/useWashProofUpload'
import { PaymentModal } from '../components/PaymentModal'
import { StaffPicker } from '../components/StaffPicker'
import { MultiStaffPicker } from '../components/MultiStaffPicker'
import { StartProcessModal } from '../components/StartProcessModal'
import { formatRupiah, formatDateTime } from '../lib/format'
import { getTicketTasks } from '../lib/ticketTasks'
import { parseStaffNames } from '../lib/staffNames'
import { useAuth } from '../context/useAuth'
import { isStaff } from '../lib/roles'
import { Icon } from '../components/Icon'
import { useLanguage } from '../context/useLanguage'

const STATUS_LABELS = {
  created: 'Dibuat',
  paid: 'Dibayar',
  diproses: 'Diproses',
  qc: 'QC',
  selesai: 'Selesai',
  closed: 'Ditutup',
  voided: 'Dibatalkan',
}

const PAYMENT_METHOD_LABELS = {
  cash: 'Tunai',
  qris: 'QRIS',
  transfer: 'Transfer',
}

// One row per task, so a vehicle and a helmet on the same ticket each show and
// take their own photos. Thumbnails with a delete button each, plus an add
// button showing the ticket-wide count. Nothing is editable once the ticket is
// closed, and a finished ticket keeps its last photo of each task (the Edge
// Function enforces both too).
function TaskPhotoRow({ treatmentId, task, photos, total, editable, keepLast, busy, onZoom, onDelete, onError, onUploaded }) {
  const { t } = useLanguage()
  const proof = useWashProofUpload({
    treatmentId,
    title: task.label,
    full: total >= MAX_WASH_PHOTOS,
    uploadFn: (id, file) => uploadWashProofPhoto(id, file, task.photoType),
    onUploaded,
    onError,
  })
  const lastLocked = keepLast && photos.length === 1

  return (
    <div className="struk-row wash-photo-row">
      <span>{t(task.label)}</span>
      <span className="wash-photo-grid">
        {photos.length === 0 && <span className="wash-photo-empty">{t('Belum ada foto')}</span>}
        {photos.map((photo) => (
          <span key={photo.id} className="wash-photo-item">
            <button
              type="button"
              className="wash-proof-thumb-btn"
              onClick={() => photo.url && onZoom(photo.url)}
              aria-label={t('Perbesar bukti foto cuci')}
            >
              {photo.url ? (
                <img src={photo.url} alt={t(task.label)} className="wash-proof-thumb" />
              ) : (
                <span className="wash-proof-thumb wash-photo-missing"><Icon name="alert" /></span>
              )}
            </button>
            {editable && (
              <button
                type="button"
                className="wash-photo-delete"
                onClick={() => onDelete(photo)}
                disabled={busy || lastLocked}
                title={lastLocked ? t('Foto terakhir tidak bisa dihapus setelah transaksi selesai') : t('Hapus foto')}
                aria-label={t('Hapus foto')}
              >
                <Icon name="close" />
              </button>
            )}
          </span>
        ))}
        {editable && (
          <button
            type="button"
            className="wash-proof-btn wash-photo-add"
            onClick={proof.open}
            disabled={busy || proof.uploading}
          >
            {proof.uploading ? (
              t('Mengunggah…')
            ) : (
              <><Icon name="camera" /> {t('Tambah Foto')} · {total}/{MAX_WASH_PHOTOS}</>
            )}
          </button>
        )}
      </span>
      {proof.capture}
    </div>
  )
}

export default function DetailTreatment() {
  const { id } = useParams()
  const navigate = useNavigate()
  const { profile } = useAuth()
  const { t, tService, tItem } = useLanguage()
  // The phone shell already names the screen in its top bar, so repeating it
  // as an <h1> here just burns a line of a short screen. Workers get a back
  // button in its place; the desk shell has no title of its own, so it keeps
  // the heading.
  const workerView = isStaff(profile)
  const [treatment, setTreatment] = useState(null)
  // [{ id, photoType, url }] — see getWashProofPhotos.
  const [washPhotos, setWashPhotos] = useState([])
  const [paymentProofUrl, setPaymentProofUrl] = useState(null)
  // Promo eligibility photo (migration 024): hasPromoPhoto gates closing,
  // promoPhotoUrl is the signed URL for the thumbnail.
  const [hasPromoPhoto, setHasPromoPhoto] = useState(false)
  const [promoPhotoUrl, setPromoPhotoUrl] = useState(null)
  // Which photo the lightbox is showing (wash proof or payment proof), or null.
  const [lightboxUrl, setLightboxUrl] = useState(null)
  const [error, setError] = useState('')
  const [photoError, setPhotoError] = useState('')
  const [busy, setBusy] = useState(false)
  const [startOpen, setStartOpen] = useState(false)
  // null | 'pay' (record payment) | 'proof' (recorded, photo missing)
  const [payMode, setPayMode] = useState(null)
  const [payError, setPayError] = useState('')

  const load = useCallback(() => {
    getTreatmentDetail(id)
      .then(async (data) => {
        setTreatment(data)
        const proofPath = data.payment?.proof_url
        setPaymentProofUrl(proofPath ? await getWashProofSignedUrl(proofPath).catch(() => null) : null)
      })
      .catch(() => setError('Gagal memuat transaksi'))
    getWashProofPhotos(id).then(setWashPhotos).catch(() => {})
    getPromoProofPhoto(id)
      .then(async (path) => {
        setHasPromoPhoto(Boolean(path))
        setPromoPhotoUrl(path ? await getWashProofSignedUrl(path).catch(() => null) : null)
      })
      .catch(() => {})
  }, [id])

  const tasks = getTicketTasks(treatment?.items, washPhotos.map((photo) => photo.photoType))
  const hasPhoto = tasks.every((task) => task.hasPhoto)

  async function handleDeletePhoto(photo) {
    if (!confirm(t('Hapus foto ini?'))) return
    setBusy(true)
    setPhotoError('')
    try {
      await deleteWashProofPhoto(id, photo.id)
      load()
    } catch (err) {
      setPhotoError(err.message || 'Gagal menghapus foto')
    } finally {
      setBusy(false)
    }
  }

  const promoProof = useWashProofUpload({
    treatmentId: id,
    uploadFn: uploadPromoProofPhoto,
    onUploaded: () => {
      setPhotoError('')
      load()
    },
    onError: setPhotoError,
  })

  const paymentProof = useWashProofUpload({
    treatmentId: id,
    uploadFn: uploadPaymentProofPhoto,
    onUploaded: () => {
      setPhotoError('')
      load()
    },
    onError: setPhotoError,
  })

  useEffect(() => {
    load()
  }, [load])

  useEffect(() => {
    if (!lightboxUrl) return
    function handleKeyDown(e) {
      if (e.key === 'Escape') setLightboxUrl(null)
    }
    window.addEventListener('keydown', handleKeyDown)
    return () => window.removeEventListener('keydown', handleKeyDown)
  }, [lightboxUrl])

  // Errors stay inside the payment modal rather than replacing the whole
  // screen. Reload either way: a failed proof upload can still leave the
  // payment itself recorded.
  async function handlePay({ paymentMethod, proofFile, priceMode, promoProofFile }) {
    setBusy(true)
    setPayError('')
    try {
      if (payMode === 'proof') {
        await uploadPaymentProofPhoto(id, proofFile)
      } else {
        await recordVerifiedPayment(id, { paymentMethod, proofFile, priceMode, promoProofFile })
      }
      setPayMode(null)
    } catch (err) {
      setPayError(err.message || 'Gagal menyimpan pembayaran')
    } finally {
      setBusy(false)
      load()
    }
  }

  async function handleAssignWash(staffNames) {
    setBusy(true)
    try {
      await assignWashStaff(id, staffNames)
      load()
    } catch {
      setError('Gagal menetapkan petugas cuci')
    } finally {
      setBusy(false)
    }
  }

  async function handleAssignQc(staffName) {
    setBusy(true)
    try {
      await assignQcStaff(id, staffName)
      load()
    } catch {
      setError('Gagal menetapkan petugas QC')
    } finally {
      setBusy(false)
    }
  }

  async function handleStartProcessing(washStaffNames) {
    setBusy(true)
    try {
      await startProcessing(id, washStaffNames)
      setStartOpen(false)
      load()
    } catch {
      setError('Gagal memulai proses')
    } finally {
      setBusy(false)
    }
  }

  async function handleMarkSelesai() {
    if (!hasRequiredStaff(treatment) || !hasPhoto) return
    setBusy(true)
    try {
      await markSelesai(id)
      load()
    } catch (err) {
      setError(err.message || 'Gagal menyelesaikan transaksi')
    } finally {
      setBusy(false)
    }
  }

  async function handleClose() {
    setBusy(true)
    try {
      await closeTreatment(id)
      load()
    } catch (err) {
      setError(err.message || 'Gagal menutup transaksi')
    } finally {
      setBusy(false)
    }
  }

  async function handleVoid() {
    if (treatment.payment) return
    if (!confirm(t('Batalkan transaksi ini?'))) return
    setBusy(true)
    try {
      await voidTreatment(id)
      load()
    } catch (err) {
      setError(err.message || 'Gagal membatalkan transaksi')
    } finally {
      setBusy(false)
    }
  }

  if (error) {
    return (
      <div className="detail-screen">
        <p className="form-error">{t(error)}</p>
      </div>
    )
  }
  if (!treatment) {
    return <div className="loading-screen">{t('Memuat...')}</div>
  }

  const isFinal = treatment.status === 'voided' || treatment.status === 'closed'
  const isPaid = Boolean(treatment.payment)
  // Closing needs a verified payment: cash, or QRIS/transfer with a proof photo.
  const paymentVerified = isPaymentVerified(treatment.payment)
  const staffReady = hasRequiredStaff(treatment)
  // A promo ticket also needs the promo eligibility photo to close.
  const promoTicket = needsPromoProof(treatment, treatment.items)
  const promoVerified = !promoTicket || hasPromoPhoto
  // In progress → done. 'qc' is a retired stage; old tickets still in it
  // finish the same way.
  const canFinish = treatment.status === 'diproses' || treatment.status === 'qc'

  return (
    <div className="detail-screen">
      {workerView ? (
        <button type="button" className="worker-back-btn" onClick={() => navigate('/')}>
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" aria-hidden="true">
            <path d="M15 5l-7 7 7 7" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
          {t('Kembali')}
        </button>
      ) : (
        <h1>{t('Detail Transaksi')}</h1>
      )}

      <div className="detail-card">
        <div className="detail-card-header">
          <div>
            <div className="detail-card-code">{treatment.treatment_code}</div>
            <div className="detail-card-plate">{treatment.plate_number || '-'}</div>
          </div>
          <div className="detail-card-badges">
            <span className={`status-badge status-${treatment.status}`}>
              {t(STATUS_LABELS[treatment.status] || treatment.status)}
            </span>
            <span
              className={`status-badge ${
                paymentVerified ? 'status-closed' : isPaid ? 'status-diproses' : 'status-created'
              }`}
            >
              {paymentVerified ? t('Lunas') : isPaid ? t('Bukti Bayar Belum Ada') : t('Belum Dibayar')}
            </span>
          </div>
        </div>

        {treatment.customer_name && (
          <div className="struk-row">
            <span>{t('Pelanggan')}</span>
            <span>{treatment.customer_name}</span>
          </div>
        )}
        <div className="struk-row">
          <span>{t('Kendaraan')}</span>
          <span>{tService(treatment.treatment_type) || '-'}</span>
        </div>
        <div className="struk-row">
          <span>{t('Staf')}</span>
          <span>{treatment.pic}</span>
        </div>
        <div className="struk-row struk-row-picker">
          <span>{t('Petugas Cuci')}</span>
          <MultiStaffPicker
            value={parseStaffNames(treatment.wash_staff)}
            onChange={handleAssignWash}
            disabled={busy || isFinal}
          />
        </div>
        <div className="struk-row">
          <span>{t('Petugas QC')}</span>
          <StaffPicker value={treatment.qc_staff} onChange={handleAssignQc} disabled={busy || isFinal} />
        </div>
        <div className="struk-row">
          <span>{t('Tanggal')}</span>
          <span>{formatDateTime(treatment.created_at)}</span>
        </div>
        {tasks.map((task) => (
          <TaskPhotoRow
            key={task.key}
            treatmentId={id}
            task={task}
            photos={washPhotos.filter((photo) => photo.photoType === task.photoType)}
            total={washPhotos.length}
            editable={!isFinal}
            keepLast={treatment.status === 'selesai'}
            busy={busy}
            onZoom={setLightboxUrl}
            onDelete={handleDeletePhoto}
            onError={setPhotoError}
            onUploaded={() => {
              setPhotoError('')
              load()
            }}
          />
        ))}
        {promoTicket && (
          <div className="struk-row">
            <span>{t('Bukti Promo')}</span>
            <span className="detail-promo-proof">
              {promoPhotoUrl ? (
                <button
                  type="button"
                  className="wash-proof-thumb-btn"
                  onClick={() => setLightboxUrl(promoPhotoUrl)}
                  aria-label={t('Perbesar bukti promo')}
                >
                  <img src={promoPhotoUrl} alt={t('Bukti promo')} className="wash-proof-thumb" />
                </button>
              ) : (
                <span>{t('Belum ada foto')}</span>
              )}
              {!isFinal && (
                <button
                  type="button"
                  className="wash-proof-btn"
                  onClick={promoProof.open}
                  disabled={busy || promoProof.uploading}
                >
                  {promoProof.uploading ? '…' : <><Icon name="camera" /> {hasPromoPhoto ? t('Ulangi Foto') : t('Foto')}</>}
                </button>
              )}
            </span>
          </div>
        )}
        {photoError && <p className="form-error">{t(photoError)}</p>}
        {isPaid && (
          <div className="struk-row">
            <span>{t('Pembayaran')}</span>
            <span>{t(PAYMENT_METHOD_LABELS[treatment.payment.payment_method] || treatment.payment.payment_method)}</span>
          </div>
        )}
        {isPaid && treatment.payment.payment_method !== 'cash' && (
          <div className="struk-row">
            <span>{t('Bukti Bayar')}</span>
            <span className="detail-promo-proof">
              {paymentProofUrl ? (
                <button
                  type="button"
                  className="wash-proof-thumb-btn"
                  onClick={() => setLightboxUrl(paymentProofUrl)}
                  aria-label={t('Perbesar bukti pembayaran')}
                >
                  <img src={paymentProofUrl} alt={t('Bukti pembayaran')} className="wash-proof-thumb" />
                </button>
              ) : (
                <span>{t('Belum ada foto')}</span>
              )}
              {!isFinal && (
                <button
                  type="button"
                  className="wash-proof-btn"
                  onClick={paymentProof.open}
                  disabled={busy || paymentProof.uploading}
                >
                  {paymentProof.uploading ? '…' : paymentProofUrl ? `📷 ${t('Ulangi Foto')}` : `📷 ${t('Foto')}`}
                </button>
              )}
            </span>
          </div>
        )}

        <hr />
        <div className="struk-items">
          {treatment.items.map((item) => (
            <div key={item.id} className="struk-item">
              <span>
                {tItem(item)} x{item.quantity}
              </span>
              {isPromoLine(item) ? (
                <span style={{ textAlign: 'right' }}>
                  <s style={{ opacity: 0.6 }}>{formatRupiah(item.normal_unit_price * item.quantity)}</s>
                  <br />
                  {formatRupiah(item.subtotal)}
                </span>
              ) : (
                <span>{formatRupiah(item.subtotal)}</span>
              )}
            </div>
          ))}
        </div>
        <hr />

        <div className="struk-row">
          <span>{t('Subtotal')}</span>
          <span>{formatRupiah(treatment.subtotal)}</span>
        </div>
        {treatment.discount > 0 && (
          <div className="struk-row">
            <span>{t('Diskon')}</span>
            <span>-{formatRupiah(treatment.discount)}</span>
          </div>
        )}
        <div className="struk-row struk-total">
          <span>{t('Total')}</span>
          <span>{formatRupiah(treatment.total)}</span>
        </div>

        {!isFinal && !paymentVerified && (
          <div className="payment-form">
            <button
              type="button"
              className="btn-primary payment-form-trigger"
              onClick={() => setPayMode(isPaid ? 'proof' : 'pay')}
              disabled={busy}
            >
              <Icon name={isPaid ? 'camera' : 'card'} /> {isPaid ? t('Foto Bukti Bayar') : t('Verifikasi Pembayaran')}
            </button>
          </div>
        )}

        {treatment.status === 'selesai' && !paymentVerified && (
          <p className="detail-hint">
            {isPaid
              ? t('Foto bukti pembayaran QRIS/transfer diperlukan sebelum transaksi bisa ditutup.')
              : t('Pembayaran harus diverifikasi sebelum transaksi bisa ditutup.')}
          </p>
        )}

        {treatment.status === 'selesai' && !promoVerified && (
          <p className="detail-hint">{t('Foto bukti promo diperlukan sebelum transaksi bisa ditutup.')}</p>
        )}

        {canFinish && !hasPhoto && (
          <p className="detail-hint">{t('Unggah bukti foto cuci terlebih dahulu sebelum menandai selesai.')}</p>
        )}

        {canFinish && !staffReady && (
          <p className="detail-hint">{t('Isi petugas cuci dan petugas QC terlebih dahulu sebelum menandai selesai.')}</p>
        )}

        {treatment.notes && (
          <p className="struk-notes">
            {t('Catatan')}: {treatment.notes}
          </p>
        )}

        <div className="detail-actions">
          <button type="button" className="btn-secondary" onClick={() => navigate(`/struk/${treatment.id}`)}>
            {t('Lihat Struk')}
          </button>
          {!isFinal && (
            <>
              {(treatment.status === 'created' || treatment.status === 'paid') && (
                <button type="button" className="btn-primary" onClick={() => setStartOpen(true)} disabled={busy}>
                  {t('Mulai Proses')}
                </button>
              )}
              {canFinish && (
                <button
                  type="button"
                  className="btn-primary"
                  onClick={handleMarkSelesai}
                  disabled={busy || !staffReady || !hasPhoto}
                  title={
                    !hasPhoto
                      ? t('Unggah bukti foto cuci terlebih dahulu')
                      : staffReady
                        ? undefined
                        : t('Isi petugas cuci dan petugas QC terlebih dahulu')
                  }
                >
                  {t('Tandai Selesai')}
                </button>
              )}
              {treatment.status === 'selesai' && paymentVerified && promoVerified && (
                <button type="button" className="btn-primary" onClick={handleClose} disabled={busy}>
                  {t('Tutup Transaksi')}
                </button>
              )}
              <button
                type="button"
                className="btn-danger"
                onClick={handleVoid}
                disabled={busy || isPaid}
                title={isPaid ? t('Transaksi yang sudah dibayar tidak bisa dibatalkan') : undefined}
              >
                {t('Batalkan')}
              </button>
            </>
          )}
        </div>
      </div>

      {startOpen && (
        <StartProcessModal
          treatment={treatment}
          busy={busy}
          onCancel={() => setStartOpen(false)}
          onConfirm={handleStartProcessing}
        />
      )}

      {payMode && (
        <PaymentModal
          total={treatment.total}
          items={treatment.items}
          hasPromoProof={hasPromoPhoto}
          busy={busy}
          error={payError}
          proofOnly={payMode === 'proof'}
          initialMethod={payMode === 'proof' ? treatment.payment?.payment_method : 'cash'}
          onCancel={() => {
            setPayMode(null)
            setPayError('')
          }}
          onConfirm={handlePay}
        />
      )}

      {promoProof.capture}
      {paymentProof.capture}

      {lightboxUrl && (
        <div className="photo-lightbox-overlay" onClick={() => setLightboxUrl(null)}>
          <button
            type="button"
            className="photo-lightbox-close"
            onClick={() => setLightboxUrl(null)}
            aria-label={t('Tutup')}
          >
            <Icon name="close" />
          </button>
          <img
            src={lightboxUrl}
            alt={t('Bukti foto')}
            className="photo-lightbox-image"
            onClick={(e) => e.stopPropagation()}
          />
        </div>
      )}
    </div>
  )
}
