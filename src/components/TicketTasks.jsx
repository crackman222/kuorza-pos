import { uploadWashProofPhoto } from '../api'
import { getTaskStage, isWashPhotoFull } from '../lib/ticketTasks'
import { useLanguage } from '../context/useLanguage'
import { Icon } from './Icon'
import { VehicleIcon } from './VehicleIcon'
import { useWashProofUpload } from './useWashProofUpload'

const STAGE_BADGES = { Menunggu: 'status-created', Diproses: 'status-diproses', Selesai: 'status-selesai' }

// The dropdown on a ticket that holds a vehicle and a helmet. Stops its own
// events: on the desk queue it sits in a row that opens the ticket on click.
export function TicketTasksToggle({ treatment, open, onToggle }) {
  const { t } = useLanguage()
  const done = treatment.tasks.filter((task) => getTaskStage(task, treatment.status) === 'Selesai').length

  return (
    <button
      type="button"
      className={`ticket-tasks-toggle ${open ? 'open' : ''}`}
      aria-expanded={open}
      onClick={(e) => {
        e.stopPropagation()
        onToggle()
      }}
      onKeyDown={(e) => e.stopPropagation()}
    >
      {t('{count} tugas · {done} selesai', { count: treatment.tasks.length, done })}
      <span className="service-category-chevron" />
    </button>
  )
}

// One box per task, each taking its own photos.
export function TicketTasks({ treatment, onUploaded }) {
  const full = isWashPhotoFull(treatment.tasks)
  return (
    <div className="ticket-tasks">
      {treatment.tasks.map((task) => (
        <TaskBox key={task.key} treatment={treatment} task={task} full={full} onUploaded={onUploaded} />
      ))}
    </div>
  )
}

function TaskBox({ treatment, task, full, onUploaded }) {
  const { t, tItems } = useLanguage()
  const stage = getTaskStage(task, treatment.status)
  const proof = useWashProofUpload({
    treatmentId: treatment.id,
    title: task.label,
    full,
    uploadFn: (id, file) => uploadWashProofPhoto(id, file, task.photoType),
    onUploaded,
  })

  return (
    <div className="ticket-task">
      <VehicleIcon name={task.items.map((item) => item.service_name).join(', ')} />
      <span className="ticket-task-name">{tItems(task.items)}</span>
      <span className={`status-badge ${STAGE_BADGES[stage]}`}>{t(stage)}</span>
      {/* Nothing to photograph until the job has started. */}
      {stage !== 'Menunggu' && (
        <button
          type="button"
          className={task.hasPhoto ? 'btn-secondary' : 'btn-primary'}
          onClick={proof.open}
          disabled={proof.uploading}
        >
          <Icon name={task.hasPhoto ? 'check' : 'camera'} /> {proof.uploading ? t('Mengunggah…') : t(task.label)}
          {task.hasPhoto && !proof.uploading && ` (${task.photoCount})`}
        </button>
      )}
      {proof.error && <p className="form-error">{t(proof.error)}</p>}
      {proof.capture}
    </div>
  )
}
