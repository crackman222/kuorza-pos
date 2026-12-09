-- 028_multiple_wash_photos
--
-- A ticket can now hold up to 10 wash photos (photo_type 'bukti_cuci' and
-- 'bukti_helm' together) instead of one per type, and staff can delete them
-- again while the ticket is open. Each upload adds a photos row with its own
-- storage path (foto_kendaraan/<id>/bukti-cuci-<uuid>); deleting removes the
-- row and the file. Both go through the upload-wash-proof Edge Function, which
-- checks the same rules first so a refused upload doesn't spend a Tinify
-- compression. This trigger is what holds when two uploads race.
--
-- Rules:
--   * at most 10 wash photos per ticket
--   * no adding or deleting once the ticket is 'closed' or 'voided'
--   * a 'selesai' ticket keeps at least one photo of each type it has, since
--     that photo is what let it finish
--
-- Promo proof ('bukti_promo') is untouched: still one per ticket, replaced in
-- place. Locking the treatment row serialises concurrent uploads per ticket.

create or replace function public.enforce_wash_photo_rules()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row public.photos;
  v_status text;
begin
  v_row := case when tg_op = 'DELETE' then old else new end;
  if v_row.photo_type not in ('bukti_cuci', 'bukti_helm') then
    return v_row;
  end if;

  select status into v_status
    from public.treatments
   where id = v_row.treatment_id
   for update;

  if v_status in ('closed', 'voided') then
    raise exception 'Transaksi sudah ditutup — foto tidak bisa diubah';
  end if;

  if tg_op = 'INSERT' then
    if (select count(*) from public.photos
         where treatment_id = new.treatment_id
           and photo_type in ('bukti_cuci', 'bukti_helm')) >= 10 then
      raise exception 'Maksimal 10 foto per transaksi';
    end if;
  elsif v_status = 'selesai' and not exists (
    select 1 from public.photos
     where treatment_id = old.treatment_id
       and photo_type = old.photo_type
       and id <> old.id
  ) then
    raise exception 'Foto terakhir tidak bisa dihapus setelah transaksi selesai';
  end if;

  return v_row;
end;
$$;

revoke execute on function public.enforce_wash_photo_rules() from public, anon, authenticated;

drop trigger if exists photos_enforce_wash_photo_rules on public.photos;
create trigger photos_enforce_wash_photo_rules
  before insert or delete on public.photos
  for each row execute function public.enforce_wash_photo_rules();
