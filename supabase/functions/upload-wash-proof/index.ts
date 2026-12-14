import { createClient } from 'npm:@supabase/supabase-js@2'

const BUCKET = 'foto_kendaraan'

// Four kinds of proof go through here, all camera-only and all compressed
// the same way:
//   'wash'    (default) — a wash-proof photo; stored at <id>/bukti-cuci-<uuid>
//             and tracked by a photos row (photo_type 'bukti_cuci')
//   'helm'    — the helmet's own wash proof, on a ticket that has a vehicle
//             too; stored at <id>/bukti-helm-<uuid> (photo_type 'bukti_helm')
//             Wash and helm photos accumulate: each upload adds one, up to
//             MAX_WASH_PHOTOS per ticket across both, and can be deleted
//             again (action=delete) until the ticket is closed. Rows from
//             before this have the fixed paths <id>/bukti-cuci / bukti-helm.
//   'promo'   — proof the customer qualifies for the promo price; stored at
//             <id>/bukti-promo and tracked by a photos row (photo_type
//             'bukti_promo'). Closing a promo ticket requires it (migration 024)
//   'payment' — a photo of the QRIS/transfer confirmation screen; stored at
//             <id>/bukti-bayar and written to the treatment's latest
//             payments.proof_url. Done here rather than from the client
//             because payments has no UPDATE policy — staff can record a
//             payment but not edit one afterwards.
const KINDS = {
  wash: { path: (id) => `${id}/bukti-cuci-${crypto.randomUUID()}`, photoType: 'bukti_cuci', multi: true },
  helm: { path: (id) => `${id}/bukti-helm-${crypto.randomUUID()}`, photoType: 'bukti_helm', multi: true },
  promo: { path: (id) => `${id}/bukti-promo`, photoType: 'bukti_promo' },
  payment: { path: (id) => `${id}/bukti-bayar` },
}

// Generous enough for a full-resolution phone photo, small enough that one
// request can't burn through the Tinify quota or the function's memory.
const MAX_UPLOAD_BYTES = 15 * 1024 * 1024

// Mirrors MAX_WASH_PHOTOS in src/api/photos.js and the photos trigger from
// migration 028, which is what actually holds under concurrent uploads.
const MAX_WASH_PHOTOS = 10
const WASH_PHOTO_TYPES = ['bukti_cuci', 'bukti_helm']
// Once a ticket is closed (or voided) its wash photos are the record.
const FROZEN_STATUSES = ['closed', 'voided']

// ALLOWED_ORIGIN is optional: set it (`supabase secrets set
// ALLOWED_ORIGIN=https://your-app.vercel.app`) to restrict which browser
// origins can read this function's response. Unset, it falls back to '*'
// (today's behavior) — the caller/profile check and treatment validation
// below are the real access control either way, CORS is just defense in
// depth.
const corsHeaders = {
  'Access-Control-Allow-Origin': Deno.env.get('ALLOWED_ORIGIN') ?? '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  })
}

// Compresses an uploaded wash-proof photo via Tinify, then stores the
// compressed result in the foto_kendaraan bucket and upserts the matching
// photos row. Runs server-side (not in the browser) because Tinify's API
// has no CORS support — a client-side call would both fail and expose the
// API key to anyone inspecting network requests.
Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders })
  }

  try {
    const tinifyApiKey = Deno.env.get('TINIFY_API_KEY')
    if (!tinifyApiKey) {
      return jsonResponse({ error: 'TINIFY_API_KEY belum diatur di secrets project.' }, 500)
    }

    const supabaseAdmin = createClient(
      Deno.env.get('SUPABASE_URL'),
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
    )

    // verify_jwt alone isn't enough: the project's anon key is itself a valid
    // JWT, so it would pass the gateway. Require a real signed-in user whose
    // profile is still active — same rule login() applies on the client.
    const callerToken = (req.headers.get('Authorization') ?? '').replace('Bearer ', '')
    const { data: callerUser, error: callerError } = await supabaseAdmin.auth.getUser(callerToken)
    if (callerError || !callerUser?.user) {
      return jsonResponse({ error: 'Tidak terautentikasi.' }, 401)
    }

    const { data: callerProfile, error: callerProfileError } = await supabaseAdmin
      .from('profiles')
      .select('is_active')
      .eq('id', callerUser.user.id)
      .maybeSingle()
    if (callerProfileError || !callerProfile?.is_active) {
      return jsonResponse({ error: 'Akun tidak aktif.' }, 403)
    }

    const form = await req.formData()
    const file = form.get('file')
    const rawTreatmentId = form.get('treatmentId')
    const action = form.get('action') ?? 'upload'

    if (!rawTreatmentId) {
      return jsonResponse({ error: 'treatmentId wajib diisi' }, 400)
    }
    // treatmentId becomes the storage folder name, so anything but a plain
    // integer could steer the upload to an arbitrary path in the bucket.
    if (typeof rawTreatmentId !== 'string' || !/^\d+$/.test(rawTreatmentId)) {
      return jsonResponse({ error: 'treatmentId tidak valid' }, 400)
    }
    const treatmentId = Number(rawTreatmentId)

    if (action === 'delete') {
      return await deleteWashPhoto(supabaseAdmin, treatmentId, form.get('photoId'))
    }
    if (action !== 'upload') {
      return jsonResponse({ error: 'Aksi tidak valid' }, 400)
    }
    if (!(file instanceof File)) {
      return jsonResponse({ error: 'file dan treatmentId wajib diisi' }, 400)
    }

    const rawKind = form.get('kind') ?? 'wash'
    if (typeof rawKind !== 'string' || !Object.hasOwn(KINDS, rawKind)) {
      return jsonResponse({ error: 'Jenis foto tidak valid' }, 400)
    }
    const kind = rawKind

    if (file.size === 0 || file.size > MAX_UPLOAD_BYTES) {
      return jsonResponse({ error: 'Ukuran foto maksimal 15 MB' }, 413)
    }
    if (file.type && !file.type.startsWith('image/')) {
      return jsonResponse({ error: 'File harus berupa foto' }, 400)
    }

    // Check before spending a Tinify compression on it.
    const { data: treatment, error: treatmentError } = await supabaseAdmin
      .from('treatments')
      .select('id, status')
      .eq('id', treatmentId)
      .maybeSingle()
    if (treatmentError) throw treatmentError
    if (!treatment) {
      return jsonResponse({ error: 'Transaksi tidak ditemukan' }, 404)
    }

    if (KINDS[kind].multi) {
      if (FROZEN_STATUSES.includes(treatment.status)) {
        return jsonResponse({ error: 'Transaksi sudah ditutup — foto tidak bisa diubah' }, 409)
      }
      const { count, error: countError } = await supabaseAdmin
        .from('photos')
        .select('id', { count: 'exact', head: true })
        .eq('treatment_id', treatmentId)
        .in('photo_type', WASH_PHOTO_TYPES)
      if (countError) throw countError
      if ((count ?? 0) >= MAX_WASH_PHOTOS) {
        return jsonResponse({ error: 'Maksimal 10 foto per transaksi' }, 409)
      }
    }

    // Payment proof attaches to a payment that already exists — the client
    // records the payment first, then sends the photo.
    let paymentId = null
    if (kind === 'payment') {
      const { data: payment, error: paymentError } = await supabaseAdmin
        .from('payments')
        .select('id, payment_method')
        .eq('treatment_id', treatmentId)
        .order('paid_at', { ascending: false })
        .limit(1)
        .maybeSingle()
      if (paymentError) throw paymentError
      if (!payment) {
        return jsonResponse({ error: 'Pembayaran belum dicatat' }, 400)
      }
      paymentId = payment.id
    }

    const originalBytes = new Uint8Array(await file.arrayBuffer())
    const authHeader = `Basic ${btoa(`api:${tinifyApiKey}`)}`

    const shrinkRes = await fetch('https://api.tinify.com/shrink', {
      method: 'POST',
      headers: { Authorization: authHeader },
      body: originalBytes,
    })

    if (!shrinkRes.ok) {
      const detail = await shrinkRes.text()
      return jsonResponse({ error: `Kompresi Tinify gagal: ${shrinkRes.status} ${detail}` }, 502)
    }

    const shrinkResult = await shrinkRes.json()
    const outputUrl = shrinkResult.output.url

    const compressedRes = await fetch(outputUrl, {
      headers: { Authorization: authHeader },
    })
    if (!compressedRes.ok) {
      return jsonResponse({ error: `Unduh hasil kompresi gagal: ${compressedRes.status}` }, 502)
    }

    const compressedBytes = new Uint8Array(await compressedRes.arrayBuffer())
    const contentType = shrinkResult.output.type || file.type || 'image/jpeg'
    const path = KINDS[kind].path(treatmentId)

    const { error: uploadError } = await supabaseAdmin.storage
      .from(BUCKET)
      .upload(path, compressedBytes, { upsert: !KINDS[kind].multi, contentType })
    if (uploadError) throw uploadError

    if (KINDS[kind].multi) {
      const { error } = await supabaseAdmin
        .from('photos')
        .insert({ treatment_id: treatmentId, image_url: path, photo_type: KINDS[kind].photoType })
      if (error) {
        // Refused (e.g. the cap, hit by a concurrent upload) — don't leave the
        // file behind with nothing pointing at it.
        await supabaseAdmin.storage.from(BUCKET).remove([path])
        throw error
      }
      return jsonResponse({
        path,
        originalSize: shrinkResult.input.size,
        compressedSize: shrinkResult.output.size,
      })
    }

    if (kind === 'payment') {
      const { error } = await supabaseAdmin
        .from('payments')
        .update({ proof_url: path })
        .eq('id', paymentId)
      if (error) throw error
      await supabaseAdmin
        .from('treatment_logs')
        .insert({ treatment_id: treatmentId, action: 'payment proof uploaded' })
      return jsonResponse({ path })
    }

    const photoType = KINDS[kind].photoType
    const { data: existing, error: fetchError } = await supabaseAdmin
      .from('photos')
      .select('id')
      .eq('treatment_id', treatmentId)
      .eq('photo_type', photoType)
      .maybeSingle()
    if (fetchError) throw fetchError

    if (existing) {
      const { error } = await supabaseAdmin
        .from('photos')
        .update({ image_url: path, uploaded_at: new Date().toISOString() })
        .eq('id', existing.id)
      if (error) throw error
    } else {
      const { error } = await supabaseAdmin
        .from('photos')
        .insert({ treatment_id: treatmentId, image_url: path, photo_type: photoType })
      if (error) throw error
    }
    if (kind === 'promo') {
      await supabaseAdmin
        .from('treatment_logs')
        .insert({ treatment_id: treatmentId, action: 'promo proof uploaded' })
    }

    return jsonResponse({
      path,
      originalSize: shrinkResult.input.size,
      compressedSize: shrinkResult.output.size,
    })
  } catch (err) {
    const message = err instanceof Error ? err.message : err?.message
    return jsonResponse({ error: message || 'Terjadi kesalahan' }, 500)
  }
})

// Removes one wash/helm photo: its photos row and its file, so a deleted shot
// stops costing storage. Only while the ticket is still open, and a finished
// ('selesai') ticket keeps at least one photo per type, since that photo is
// what let it finish. Same rules as the photos trigger from migration 028.
async function deleteWashPhoto(supabaseAdmin, treatmentId, rawPhotoId) {
  if (typeof rawPhotoId !== 'string' || !/^\d+$/.test(rawPhotoId)) {
    return jsonResponse({ error: 'photoId tidak valid' }, 400)
  }

  const { data: photo, error: photoError } = await supabaseAdmin
    .from('photos')
    .select('id, treatment_id, photo_type, image_url')
    .eq('id', Number(rawPhotoId))
    .maybeSingle()
  if (photoError) throw photoError
  if (!photo || photo.treatment_id !== treatmentId || !WASH_PHOTO_TYPES.includes(photo.photo_type)) {
    return jsonResponse({ error: 'Foto tidak ditemukan' }, 404)
  }

  const { data: treatment, error: treatmentError } = await supabaseAdmin
    .from('treatments')
    .select('status')
    .eq('id', treatmentId)
    .single()
  if (treatmentError) throw treatmentError
  if (FROZEN_STATUSES.includes(treatment.status)) {
    return jsonResponse({ error: 'Transaksi sudah ditutup — foto tidak bisa diubah' }, 409)
  }
  if (treatment.status === 'selesai') {
    const { count, error } = await supabaseAdmin
      .from('photos')
      .select('id', { count: 'exact', head: true })
      .eq('treatment_id', treatmentId)
      .eq('photo_type', photo.photo_type)
    if (error) throw error
    if ((count ?? 0) <= 1) {
      return jsonResponse({ error: 'Foto terakhir tidak bisa dihapus setelah transaksi selesai' }, 409)
    }
  }

  const { error: deleteError } = await supabaseAdmin.from('photos').delete().eq('id', photo.id)
  if (deleteError) throw deleteError

  // The row is gone either way; a file that fails to delete is only wasted
  // space, not a broken ticket, so it doesn't fail the request.
  const { error: removeError } = await supabaseAdmin.storage.from(BUCKET).remove([photo.image_url])
  if (removeError) console.error('Gagal menghapus file foto:', photo.image_url, removeError)

  await supabaseAdmin
    .from('treatment_logs')
    .insert({ treatment_id: treatmentId, action: 'wash photo deleted' })

  return jsonResponse({ deleted: photo.id })
}
