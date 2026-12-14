import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useWashProofUpload } from './useWashProofUpload'
import { StartProcessModal } from './StartProcessModal'
import { PaymentModal } from './PaymentModal'
import { Icon } from './Icon'
import { VehicleIcon } from './VehicleIcon'
import { TicketTasks, TicketTasksToggle } from './TicketTasks'
import { hasRequiredStaff, uploadPromoProofPhoto } from '../api'
import { formatDateTime, ticketLabel } from '../lib/format'
import { daysOpen, isOverdue } from '../lib/taskReminder'
import { useLanguage } from '../context/useLanguage'

// Which chunky button a ticket shows is entirely a function of its status,
// and it mirrors the ladder in DetailTreatment exactly — same API calls,
// same order, same photo gate on 'diproses'. 'qc' is a retired stage kept only
// so the odd old ticket still sitting in it can be finished. A worker on the floor shouldn't
// have to open a ticket to advance it; the mockup's whole layout is built
// around that one big button being right there on the card.
const ACTIONS = {
  created: { label: 'Mulai Proses', tone: 'blue', action: 'start' },
  paid: { label: 'Mulai Proses', tone: 'blue', action: 'start' },
  diproses: { label: 'Tandai Selesai', tone: 'green', action: 'done' },
  qc: { label: 'Tandai Selesai', tone: 'green', action: 'done' },
  selesai: { label: 'Tutup Transaksi', tone: 'green', action: 'close' },
}

// The three stages a ticket moves through, as the progress line on the card.
// 'paid' is still waiting: paying up front doesn't start the wash.
const STAGES = ['Menunggu', 'Diproses', 'Selesai']
const STAGE_BY_STATUS = { created: 0, paid: 0, diproses: 1, qc: 1, selesai: 2 }

// Services only: "Parfum Mobil" off the shelf doesn't make it a car ticket.
function serviceNames(items) {
  return (items ?? [])
    .filter((item) => item.shelf_item_id == null)
    .map((item) => item.service_name)
    .join(', ')
}

export function QueueCard({ treatment, busy, onUploaded, onPromoUploaded, onAdvance, onPay }) {
  const navigate = useNavigate()
  const { t, tService, tItems } = useLanguage()
  const [startOpen, setStartOpen] = useState(false)
  // null | 'pay' (record payment) | 'proof' (payment recorded, photo missing)
  const [payMode, setPayMode] = useState(null)
  const [payError, setPayError] = useState('')
  const overdue = isOverdue(treatment.created_at)
  const open = () => navigate(`/treatment/${treatment.id}`)

  const step = ACTIONS[treatment.status]
  const stage = STAGE_BY_STATUS[treatment.status] ?? 0
  // Finishing a ticket that's in progress needs a wash photo (DetailTreatment
  // applies the same gate). Rather than a dead button plus a camera somewhere
  // else on the card, the main button *is* the photo step until there is one:
  // it opens the camera, and once the upload lands it turns into Tandai
  // Selesai. Finishing stays a separate press, so a blurry shot can be caught
  // before the ticket moves.
  const photosTaken = treatment.tasks.filter((task) => task.hasPhoto).length
  const needsPhoto = treatment.status === 'diproses' && photosTaken < treatment.tasks.length
  // A vehicle and a helmet on one ticket: each is its own box with its own
  // photo, behind a dropdown. The main button opens that instead of the camera.
  const grouped = treatment.tasks.length > 1
  const [tasksOpen, setTasksOpen] = useState(false)
  const proof = useWashProofUpload({ treatmentId: treatment.id, onUploaded })
  // Same idea for the crew: markSelesai refuses a ticket with no wash or QC
  // worker. The pickers live on Detail Transaksi, not the card, so the button
  // takes them there instead of sitting disabled.
  const needsStaff = step?.action === 'done' && !hasRequiredStaff(treatment)
  // And for closing: a ticket only closes once its payment is verified (cash
  // recorded, or QRIS/transfer with a proof photo). Until then the button is
  // the payment step itself.
  const needsPayment = step?.action === 'close' && !treatment.isPaid
  const needsPaymentProof = step?.action === 'close' && treatment.isPaid && !treatment.isPaymentVerified
  // A promo ticket also needs the promo eligibility photo before it closes
  // (migration 024). Normally taken on Transaksi Baru; this is the retry when
  // that upload failed.
  const needsPromoPhoto = step?.action === 'close' && treatment.needsPromoProof && !treatment.hasPromoProof
  const promoProof = useWashProofUpload({
    treatmentId: treatment.id,
    onUploaded: onPromoUploaded,
    uploadFn: uploadPromoProofPhoto,
  })

  async function handlePay(payment) {
    setPayError('')
    try {
      await onPay(treatment, { ...payment, proofOnly: payMode === 'proof' })
      setPayMode(null)
    } catch (err) {
      setPayError(err.message || 'Gagal menyimpan pembayaran')
    }
  }

  return (
    <article className={`queue-card ${overdue ? 'overdue' : ''}`}>
      <div
        className="queue-card-main"
        role="link"
        tabIndex={0}
        onClick={open}
        onKeyDown={(e) => e.key === 'Enter' && open()}
      >
        <div className="queue-card-head">
          <VehicleIcon name={serviceNames(treatment.treatment_items)} />
          {/* The vehicle leads — it's what a worker looks for on the lot — with
              the plate smaller underneath. No vehicle (e.g. a helmet-only
              ticket) means the plate/name takes the heading as before.
              A plate is a registration mark and reads as one — wide tracking.
              A customer name standing in for it is just a name, so it doesn't
              get the same treatment or it looks like a plate at a glance. */}
          <div className="queue-card-title">
            {treatment.treatment_type && (
              <span className="queue-card-vehicle">{tService(treatment.treatment_type)}</span>
            )}
            <span
              className={`queue-card-plate ${treatment.plate_number ? '' : 'queue-card-plate-name'} ${
                treatment.treatment_type ? 'queue-card-plate-sub' : ''
              }`}
            >
              {ticketLabel(treatment)}
            </span>
          </div>
          {/* Payment and overdue stack in one right-hand column: side by side
              they fought the heading for width on a phone. The work status is
              the progress line below. */}
          <div className="queue-card-badges">
            <span
              className={`status-badge ${
                treatment.isPaymentVerified ? 'status-closed' : treatment.isPaid ? 'status-diproses' : 'status-created'
              }`}
            >
              {treatment.isPaymentVerified
                ? t('Lunas')
                : treatment.isPaid
                  ? t('Tanpa Bukti')
                  : t('Belum Dibayar')}
            </span>
            {overdue && (
              <span className="overdue-badge"><Icon name="alert" /> {t('{days} hari', { days: daysOpen(treatment.created_at) })}</span>
            )}
          </div>
        </div>

        <ol className="queue-card-stages">
          {STAGES.map((label, i) => (
            <li
              key={label}
              className={i < stage ? 'done' : i === stage ? 'current' : ''}
              aria-current={i === stage ? 'step' : undefined}
            >
              {t(label)}
            </li>
          ))}
        </ol>

        {/* The code never leads, but it never disappears either: it's what the
            receipt prints and what a supervisor searches on. Shown in full —
            the last four digits alone are only unique within a day, and the
            queue deliberately spans days. */}
        <div className="queue-card-ref">
          <span>{treatment.treatment_code}</span>
          {/* Only when the name isn't already the heading above. */}
          {treatment.plate_number && treatment.customer_name && (
            <span>{treatment.customer_name}</span>
          )}
        </div>

        <p className="queue-card-service">{tItems(treatment.treatment_items) || '-'}</p>

        <div className="queue-card-meta">
          {treatment.pic && <span>{treatment.pic}</span>}
          <span>{formatDateTime(treatment.created_at)}</span>
        </div>
      </div>

      {grouped && (
        <div className="queue-card-tasks">
          <TicketTasksToggle treatment={treatment} open={tasksOpen} onToggle={() => setTasksOpen((open) => !open)} />
          {tasksOpen && <TicketTasks treatment={treatment} onUploaded={onUploaded} />}
        </div>
      )}

      <div className="queue-card-actions">
        {needsPhoto && grouped && !tasksOpen ? (
          <button type="button" className="worker-btn worker-btn-blue" onClick={() => setTasksOpen(true)}>
            <Icon name="camera" /> {t('Foto Tugas')} ({photosTaken}/{treatment.tasks.length})
          </button>
        ) : needsPhoto && grouped ? (
          <button type="button" className="worker-btn worker-btn-green" disabled>
            {t('Tandai Selesai')}
          </button>
        ) : needsPhoto ? (
          <button
            type="button"
            className="worker-btn worker-btn-blue"
            onClick={proof.open}
            disabled={busy || proof.uploading}
          >
            {proof.uploading ? t('Mengunggah…') : <><Icon name="camera" /> {t('Foto Bukti Cuci')}</>}
          </button>
        ) : needsStaff ? (
          <button type="button" className="worker-btn worker-btn-blue" onClick={open} disabled={busy}>
            {t('Pilih Petugas')}
          </button>
        ) : needsPayment ? (
          <button
            type="button"
            className="worker-btn worker-btn-blue"
            onClick={() => setPayMode('pay')}
            disabled={busy}
          >
            <Icon name="card" /> {t('Verifikasi Pembayaran')}
          </button>
        ) : needsPaymentProof ? (
          <button
            type="button"
            className="worker-btn worker-btn-blue"
            onClick={() => setPayMode('proof')}
            disabled={busy}
          >
            <Icon name="camera" /> {t('Foto Bukti Bayar')}
          </button>
        ) : needsPromoPhoto ? (
          <button
            type="button"
            className="worker-btn worker-btn-blue"
            onClick={promoProof.open}
            disabled={busy || promoProof.uploading}
          >
            {promoProof.uploading ? t('Mengunggah…') : <><Icon name="camera" /> {t('Foto Bukti Promo')}</>}
          </button>
        ) : step ? (
          <button
            type="button"
            className={`worker-btn worker-btn-${step.tone}`}
            onClick={() => (step.action === 'start' ? setStartOpen(true) : onAdvance(treatment.id, step.action))}
            disabled={busy}
          >
            {t(step.label)}
          </button>
        ) : (
          <span className="worker-btn-static">{t('Siap Diambil')}</span>
        )}
        <button type="button" className="worker-btn worker-btn-ghost" onClick={open} aria-label={t('Lihat detail transaksi')}>
          <Icon name="info" />
        </button>
        {/* Outside .queue-card-main on purpose: that area navigates on click,
            and a stray navigation mid-capture would drop the photo. */}
        {proof.capture}
        {promoProof.capture}
      </div>
      {startOpen && (
        <StartProcessModal
          treatment={treatment}
          busy={busy}
          onCancel={() => setStartOpen(false)}
          onConfirm={async (names) => {
            await onAdvance(treatment.id, 'start', names)
            setStartOpen(false)
          }}
        />
      )}
      {payMode && (
        <PaymentModal
          total={treatment.total}
          items={treatment.treatment_items}
          hasPromoProof={treatment.hasPromoProof}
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
      {proof.error && <p className="form-error queue-card-proof-error">{t(proof.error)}</p>}
      {promoProof.error && <p className="form-error queue-card-proof-error">{t(promoProof.error)}</p>}
    </article>
  )
}
