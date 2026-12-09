import { supabase } from '../lib/supabase'
import { extractFunctionErrorMessage } from '../lib/functionError'

const BUCKET = 'foto_kendaraan'
export const WASH_PROOF_TYPE = 'bukti_cuci'
// The helmet's own photo when the ticket has a vehicle too, so the two can't
// overwrite each other — see lib/ticketTasks.js.
export const HELM_PROOF_TYPE = 'bukti_helm'
export const WASH_PHOTO_TYPES = [WASH_PROOF_TYPE, HELM_PROOF_TYPE]
// Per ticket, vehicle and helmet photos together. The Edge Function and the
// photos trigger (migration 028) enforce the same number.
export const MAX_WASH_PHOTOS = 10

// Each upload adds one more wash photo (its own storage path and photos row),
// up to MAX_WASH_PHOTOS per ticket, and only while the ticket is open.
// Compression happens server-side (Edge Function `upload-wash-proof`) via
// Tinify — Tinify's API has no CORS support, so it can't be called directly
// from the browser without exposing the API key.
export async function uploadWashProofPhoto(treatmentId, file, photoType = WASH_PROOF_TYPE) {
  const form = new FormData()
  form.append('file', file)
  form.append('treatmentId', String(treatmentId))
  if (photoType === HELM_PROOF_TYPE) form.append('kind', 'helm')

  const { data, error } = await supabase.functions.invoke('upload-wash-proof', { body: form })
  if (error) throw new Error(await extractFunctionErrorMessage(error, 'Gagal mengunggah foto'))
  return data.path
}

// Photo of the QRIS/transfer confirmation screen. Same Edge Function and
// compression as the wash proof; the function writes the stored path onto the
// treatment's latest payments.proof_url itself (staff have no UPDATE on
// payments), so the payment must be recorded before calling this.
export async function uploadPaymentProofPhoto(treatmentId, file) {
  const form = new FormData()
  form.append('file', file)
  form.append('treatmentId', String(treatmentId))
  form.append('kind', 'payment')

  const { data, error } = await supabase.functions.invoke('upload-wash-proof', { body: form })
  if (error) throw new Error(await extractFunctionErrorMessage(error, 'Gagal mengunggah bukti pembayaran'))
  return data.path
}

// Proof the customer qualifies for the promo price (migration 024). Same
// function and storage as the wash proof, tracked by a photos row with
// photo_type 'bukti_promo'; re-uploading replaces it. A promo ticket can't
// close without it.
export const PROMO_PROOF_TYPE = 'bukti_promo'

export async function uploadPromoProofPhoto(treatmentId, file) {
  const form = new FormData()
  form.append('file', file)
  form.append('treatmentId', String(treatmentId))
  form.append('kind', 'promo')

  const { data, error } = await supabase.functions.invoke('upload-wash-proof', { body: form })
  if (error) throw new Error(await extractFunctionErrorMessage(error, 'Gagal mengunggah bukti promo'))
  return data.path
}

export async function getPromoProofPhoto(treatmentId) {
  const { data, error } = await supabase
    .from('photos')
    .select('image_url')
    .eq('treatment_id', treatmentId)
    .eq('photo_type', PROMO_PROOF_TYPE)
    .maybeSingle()
  if (error) throw error
  return data?.image_url ?? null
}

// Removes one wash photo, row and file. The Edge Function does it because
// staff have no write rights on photos; it refuses once the ticket is closed,
// and won't take a finished ticket's last photo of a type.
export async function deleteWashProofPhoto(treatmentId, photoId) {
  const form = new FormData()
  form.append('action', 'delete')
  form.append('treatmentId', String(treatmentId))
  form.append('photoId', String(photoId))

  const { error } = await supabase.functions.invoke('upload-wash-proof', { body: form })
  if (error) throw new Error(await extractFunctionErrorMessage(error, 'Gagal menghapus foto'))
}

// [{ id, photoType, url }] for a ticket's wash photos, oldest first. One
// request signs them all; a photo whose URL can't be signed has url null.
export async function getWashProofPhotos(treatmentId) {
  const { data, error } = await supabase
    .from('photos')
    .select('id, photo_type, image_url')
    .eq('treatment_id', treatmentId)
    .in('photo_type', WASH_PHOTO_TYPES)
    .order('uploaded_at', { ascending: true })
    .order('id', { ascending: true })
  if (error) throw error
  if (!data.length) return []

  const { data: signed } = await supabase.storage
    .from(BUCKET)
    .createSignedUrls(data.map((row) => row.image_url), 60 * 60)
  const urls = new Map((signed ?? []).filter((s) => !s.error).map((s) => [s.path, s.signedUrl]))
  return data.map((row) => ({ id: row.id, photoType: row.photo_type, url: urls.get(row.image_url) ?? null }))
}

// Maps treatment_id -> storage path, for showing an "attached" badge across a list.
export async function getWashProofSignedUrl(path) {
  const { data, error } = await supabase.storage.from(BUCKET).createSignedUrl(path, 60 * 60)
  if (error) throw error
  return data.signedUrl
}
