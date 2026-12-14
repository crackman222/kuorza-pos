import { HELM_PROOF_TYPE, MAX_WASH_PHOTOS, WASH_PROOF_TYPE } from '../api/photos'

// A ticket with both a vehicle and a helmet on it is two jobs, each with its
// own photo. Everything else is one job with the usual wash proof, helmet-only
// tickets included. The crew and the ticket's status stay shared.
//
// `photoTypes` is the photos.photo_type of every photo the ticket has, one
// entry per photo — a task can hold several.
export function getTicketTasks(items, photoTypes = []) {
  const services = (items ?? []).filter((item) => item.shelf_item_id == null)
  const helm = services.filter((item) => /\bhelm\b/i.test(item.service_name))
  const vehicle = services.filter((item) => !helm.includes(item))

  const tasks =
    helm.length > 0 && vehicle.length > 0
      ? [
          { key: 'vehicle', label: 'Foto Kendaraan', photoType: WASH_PROOF_TYPE, items: vehicle },
          { key: 'helm', label: 'Foto Helm', photoType: HELM_PROOF_TYPE, items: helm },
        ]
      : [{ key: 'wash', label: 'Bukti Foto', photoType: WASH_PROOF_TYPE, items: services }]

  return tasks.map((task) => {
    const photoCount = photoTypes.filter((type) => type === task.photoType).length
    return { ...task, photoCount, hasPhoto: photoCount > 0 }
  })
}

// True once the ticket holds MAX_WASH_PHOTOS wash photos across its tasks.
export function isWashPhotoFull(tasks) {
  return tasks.reduce((sum, task) => sum + task.photoCount, 0) >= MAX_WASH_PHOTOS
}

// Where one task stands: it starts with the ticket and is done once its photo
// is in. Same wording as the stages on the queue card.
export function getTaskStage(task, ticketStatus) {
  if (ticketStatus === 'created' || ticketStatus === 'paid') return 'Menunggu'
  const working = ticketStatus === 'diproses' || ticketStatus === 'qc'
  return working && !task.hasPhoto ? 'Diproses' : 'Selesai'
}
