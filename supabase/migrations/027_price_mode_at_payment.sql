-- 027_price_mode_at_payment
--
-- The promo choice moves from ticket creation to the moment the customer pays.
-- Tickets are now created at normal price (the client sends p_price_mode =
-- 'normal'; create_treatment() itself is unchanged) and the cashier decides
-- promo or not in the payment dialog.
--
-- record_payment() gains p_price_mode (default null = leave prices alone, so
-- the proof-only and cash-as-is paths behave as before). When given, and
-- before the payment row is written, service lines are re-priced from the
-- catalog in the same transaction:
--   'promo'  -> services.promo_price where it is set and below the line's
--               normal_unit_price (matched by the line's service_name, the
--               same snapshot-by-name the rest of the app uses)
--   'normal' -> back to normal_unit_price
-- Shelf lines and pre-020 lines (normal_unit_price null) are never touched.
-- treatments.subtotal/total are recomputed (total = subtotal - the ticket's
-- existing discount; new tickets have none). One payment per ticket, so the
-- price can only change while the ticket is unpaid.
--
-- The promo proof photo rule (024) is unchanged: a ticket with a promo line
-- can't close without it. requires_promo_proof is forced true when promo is
-- applied so a ticket created before 024 can't dodge it by toggling.

drop function if exists public.record_payment(bigint, text);

create or replace function public.record_payment(
  p_treatment_id   bigint,
  p_payment_method text,
  p_price_mode     text default null
)
returns public.payments
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_treatment public.treatments;
  v_payment   public.payments;
  v_subtotal  numeric;
begin
  if not public.is_active_user() then
    raise exception 'Akun tidak aktif — hubungi admin';
  end if;

  if p_payment_method is null or p_payment_method not in ('cash', 'qris', 'transfer') then
    raise exception 'Metode pembayaran tidak valid';
  end if;
  if p_price_mode is not null and p_price_mode not in ('promo', 'normal') then
    raise exception 'Mode harga tidak valid';
  end if;

  -- Lock the ticket so two devices can't both record a payment.
  select * into v_treatment
    from public.treatments
   where id = p_treatment_id
     for update;
  if not found then
    raise exception 'Transaksi tidak ditemukan';
  end if;

  if v_treatment.status in ('closed', 'voided') then
    raise exception 'Transaksi yang sudah ditutup atau dibatalkan tidak bisa diubah';
  end if;

  if exists (select 1 from public.payments where treatment_id = p_treatment_id) then
    raise exception 'Pembayaran sudah dicatat';
  end if;

  if p_price_mode is not null then
    update public.treatment_items ti
       set unit_price = priced.price,
           subtotal   = priced.price * ti.quantity
      from (
        select i.id,
               case
                 when p_price_mode = 'promo' and sp.promo_price is not null
                      and sp.promo_price < i.normal_unit_price
                 then sp.promo_price
                 else i.normal_unit_price
               end as price
          from public.treatment_items i
          left join lateral (
            select s.promo_price from public.services s
             where s.name = i.service_name
             order by s.id limit 1
          ) sp on true
         where i.treatment_id = p_treatment_id
           and i.shelf_item_id is null
           and i.normal_unit_price is not null
      ) priced
     where ti.id = priced.id;

    select coalesce(sum(subtotal), 0) into v_subtotal
      from public.treatment_items
     where treatment_id = p_treatment_id;

    update public.treatments
       set subtotal = v_subtotal,
           total = greatest(v_subtotal - coalesce(discount, 0), 0),
           requires_promo_proof = requires_promo_proof
             or (p_price_mode = 'promo' and public.treatment_has_promo(p_treatment_id)),
           updated_at = now()
     where id = p_treatment_id
    returning * into v_treatment;

    insert into public.treatment_logs (treatment_id, action)
    values (p_treatment_id, 'price mode set to ' || p_price_mode);
  end if;

  insert into public.payments (treatment_id, amount, payment_method)
  values (p_treatment_id, coalesce(v_treatment.total, 0), p_payment_method)
  returning * into v_payment;

  if v_treatment.status = 'created' then
    update public.treatments
       set status = 'paid', updated_at = now()
     where id = p_treatment_id;
    insert into public.treatment_logs (treatment_id, action)
    values (p_treatment_id, 'status changed to paid');
  else
    insert into public.treatment_logs (treatment_id, action)
    values (p_treatment_id, 'payment recorded');
  end if;

  return v_payment;
end;
$function$;

revoke all on function public.record_payment(bigint, text, text) from public, anon;
grant execute on function public.record_payment(bigint, text, text) to authenticated;
