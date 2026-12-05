-- Baseline: the whole `public` schema as of 2026-12-03, dumped with
-- scripts/dump-schema.sh. It already includes migrations 001–023.
-- A fresh project gets this file, then supabase/baseline/extras.sql, then
-- only the numbered migrations after 023. Apply with psql
-- (scripts/apply-sql.sh), not the SQL Editor: the file holds psql
-- meta-commands.

--
-- PostgreSQL database dump
--

\restrict ob6xG145f7lL9WUgeH781Naez9jUw4UBjg1rgeXbIKLbDlwnIcYPJominSwwblc

-- Dumped from database version 17.6
-- Dumped by pg_dump version 17.12

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA IF NOT EXISTS "public";


--
-- Name: SCHEMA "public"; Type: COMMENT; Schema: -; Owner: -
--



--
-- Name: payment_method; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE "public"."payment_method" AS ENUM (
    'cash',
    'qris',
    'transfer'
);


--
-- Name: transaction_status; Type: TYPE; Schema: public; Owner: -
--

CREATE TYPE "public"."transaction_status" AS ENUM (
    'open',
    'closed',
    'voided'
);


--
-- Name: add_cash_expense("date", "text", "text", numeric, "text"); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."add_cash_expense"("p_date" "date", "p_channel" "text", "p_category" "text", "p_amount" numeric, "p_note" "text" DEFAULT NULL::"text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_today date := ((now() at time zone 'Asia/Jakarta') - interval '4 hours')::date;
  v_note  text := nullif(btrim(p_note), '');
begin
  if not public.is_supervisor() then
    raise exception 'Hanya supervisor yang bisa mencatat pengeluaran';
  end if;
  if p_date is null or p_channel not in ('cash', 'transfer') then
    raise exception 'Sumber dana tidak valid';
  end if;
  if p_category is null or p_category not in ('operasional', 'lain') then
    raise exception 'Kategori pengeluaran tidak valid';
  end if;
  if p_amount is null or p_amount <= 0 or p_amount <> round(p_amount) then
    raise exception 'Jumlah harus bilangan Rupiah lebih dari nol';
  end if;
  if p_date > v_today then
    raise exception 'Tanggal tidak boleh di masa depan';
  end if;
  if public.is_cash_day_closed(p_date) then
    raise exception 'Hari ini sudah ditutup';
  end if;
  if v_note is null then
    raise exception 'Keterangan pengeluaran wajib diisi';
  end if;

  insert into public.cash_expenses (business_date, channel, category, amount, note)
  values (p_date, p_channel, p_category, p_amount, v_note);
end;
$$;


--
-- Name: add_kasbon_entry("uuid", "date", "text", numeric, "text", "text"); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."add_kasbon_entry"("p_profile_id" "uuid", "p_date" "date", "p_type" "text", "p_amount" numeric, "p_note" "text" DEFAULT NULL::"text", "p_channel" "text" DEFAULT NULL::"text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_today   date := ((now() at time zone 'Asia/Jakarta') - interval '4 hours')::date;
  v_balance numeric;
  v_note    text := nullif(btrim(p_note), '');
begin
  if not public.is_supervisor() then
    raise exception 'Hanya supervisor yang bisa mencatat kasbon';
  end if;
  if p_profile_id is null or p_date is null or p_type is null then
    raise exception 'Data kasbon tidak lengkap';
  end if;
  if p_type not in ('saldo_awal', 'pinjam', 'koreksi') then
    raise exception 'Jenis kasbon tidak valid';
  end if;
  if p_amount is null or p_amount <= 0 or p_amount <> round(p_amount) then
    raise exception 'Jumlah harus bilangan Rupiah lebih dari nol';
  end if;
  if p_date > v_today then
    raise exception 'Tanggal tidak boleh di masa depan';
  end if;
  if public.is_cash_day_closed(p_date) then
    raise exception 'Hari ini sudah ditutup';
  end if;
  if p_type = 'pinjam' and (p_channel is null or p_channel not in ('cash', 'transfer')) then
    raise exception 'Pilih sumber dana: tunai atau transfer';
  end if;
  if p_type <> 'pinjam' and p_channel is not null then
    raise exception 'Sumber dana hanya untuk pinjaman baru';
  end if;

  perform 1 from public.profiles where id = p_profile_id for update;
  if not found then
    raise exception 'Staf tidak ditemukan';
  end if;

  v_balance := public.kasbon_balance(p_profile_id);

  if p_type = 'pinjam' and not exists (
    select 1 from public.profiles where id = p_profile_id and is_active
  ) then
    raise exception 'Staf tidak aktif';
  end if;

  if p_type = 'saldo_awal' and exists (
    select 1 from public.kasbon_entries where profile_id = p_profile_id
  ) then
    raise exception 'Saldo awal hanya bisa dicatat sekali, sebelum catatan lain';
  end if;

  if p_type = 'koreksi' then
    if v_note is null then
      raise exception 'Alasan koreksi wajib diisi';
    end if;
    if p_amount > v_balance then
      raise exception 'Koreksi melebihi sisa kasbon';
    end if;
  end if;

  insert into public.kasbon_entries (profile_id, entry_date, type, amount, note, channel)
  values (p_profile_id, p_date, p_type, p_amount, v_note, p_channel);
end;
$$;


SET default_tablespace = '';

SET default_table_access_method = "heap";

--
-- Name: shelf_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."shelf_items" (
    "id" bigint NOT NULL,
    "name" "text" NOT NULL,
    "price" numeric DEFAULT 0 NOT NULL,
    "stock" integer DEFAULT 0 NOT NULL,
    "is_active" boolean DEFAULT true NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "shelf_items_stock_check" CHECK (("stock" >= 0))
);


--
-- Name: add_shelf_stock(bigint, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."add_shelf_stock"("item_id" bigint, "amount" integer) RETURNS "public"."shelf_items"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  result public.shelf_items;
begin
  if not public.is_supervisor() then
    raise exception 'Hanya supervisor yang dapat mengubah stok';
  end if;
  if amount is null or amount = 0 then
    raise exception 'Jumlah stok tidak valid';
  end if;
  if not exists (select 1 from public.shelf_items where id = item_id) then
    raise exception 'Barang tidak ditemukan';
  end if;

  update public.shelf_items
     set stock = stock + amount
   where id = item_id
     and stock + amount >= 0
  returning * into result;

  if not found then
    raise exception 'Stok tidak boleh kurang dari nol';
  end if;

  return result;
end;
$$;


--
-- Name: close_cash_day("date", numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."close_cash_day"("p_date" "date", "p_counted_cash" numeric) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_today      date := ((now() at time zone 'Asia/Jakarta') - interval '4 hours')::date;
  v_start      timestamptz := (p_date::timestamp + interval '4 hours') at time zone 'Asia/Jakarta';
  v_end        timestamptz := ((p_date::timestamp + interval '4 hours') at time zone 'Asia/Jakarta') + interval '1 day';
  v_opening    numeric;
  v_cash_in    numeric;
  v_noncash_in numeric;
  v_cash_out   numeric;
  v_expected   numeric;
begin
  if not public.is_supervisor() then
    raise exception 'Hanya supervisor yang bisa menutup hari';
  end if;
  if p_date is null or p_counted_cash is null or p_counted_cash < 0 or p_counted_cash <> round(p_counted_cash) then
    raise exception 'Uang tunai terhitung harus bilangan Rupiah, minimal nol';
  end if;
  if p_date > v_today then
    raise exception 'Tanggal tidak boleh di masa depan';
  end if;
  if public.is_cash_day_closed(p_date) then
    raise exception 'Hari ini sudah ditutup';
  end if;

  select coalesce(opening_cash, 0) into v_opening
    from public.cash_days where business_date = p_date;
  v_opening := coalesce(v_opening, 0);

  select coalesce(sum(amount) filter (where payment_method = 'cash'), 0),
         coalesce(sum(amount) filter (where payment_method in ('qris', 'transfer')), 0)
    into v_cash_in, v_noncash_in
    from public.payments
   where paid_at >= v_start and paid_at < v_end;

  select
    coalesce((select sum(amount) from public.cash_expenses
               where business_date = p_date and channel = 'cash'), 0)
    + coalesce((select sum(amount) from public.kasbon_entries
                 where entry_date = p_date and type = 'pinjam' and channel = 'cash'), 0)
    into v_cash_out;

  v_expected := v_opening + v_cash_in - v_cash_out;

  insert into public.cash_days (
    business_date, opening_cash, closed_at, closed_by,
    cash_income, noncash_income, expected_cash, counted_cash, difference
  ) values (
    p_date, v_opening, now(), auth.uid(),
    v_cash_in, v_noncash_in, v_expected, p_counted_cash, p_counted_cash - v_expected
  )
  on conflict (business_date) do update set
    closed_at = excluded.closed_at, closed_by = excluded.closed_by,
    cash_income = excluded.cash_income, noncash_income = excluded.noncash_income,
    expected_cash = excluded.expected_cash, counted_cash = excluded.counted_cash,
    difference = excluded.difference, updated_at = now();
end;
$$;


--
-- Name: consume_shelf_stock(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."consume_shelf_stock"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  if new.shelf_item_id is null then
    return new;
  end if;

  update public.shelf_items
     set stock = stock - new.quantity
   where id = new.shelf_item_id
     and stock >= new.quantity;

  if not found then
    raise exception 'Stok tidak mencukupi' using errcode = 'check_violation';
  end if;

  return new;
end;
$$;


--
-- Name: treatments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."treatments" (
    "id" bigint NOT NULL,
    "treatment_code" "text" NOT NULL,
    "customer_name" "text",
    "plate_number" "text",
    "treatment_type" "text",
    "pic" "text",
    "status" "text" DEFAULT 'created'::"text" NOT NULL,
    "notes" "text",
    "created_at" timestamp with time zone DEFAULT "now"(),
    "updated_at" timestamp with time zone DEFAULT "now"(),
    "subtotal" numeric DEFAULT 0,
    "discount" numeric DEFAULT 0,
    "total" numeric DEFAULT 0,
    "wash_staff" "text",
    "qc_staff" "text",
    "customer_phone" "text",
    "requires_promo_proof" boolean DEFAULT true NOT NULL,
    CONSTRAINT "treatments_discount_check" CHECK (("discount" >= (0)::numeric))
);


--
-- Name: create_treatment("text", "text", "jsonb", "text", "text", "text", "text", numeric, "text", "text", "text"); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."create_treatment"("p_customer_name" "text", "p_customer_phone" "text", "p_items" "jsonb", "p_plate_number" "text" DEFAULT NULL::"text", "p_treatment_type" "text" DEFAULT NULL::"text", "p_notes" "text" DEFAULT NULL::"text", "p_price_mode" "text" DEFAULT 'promo'::"text", "p_discount" numeric DEFAULT 0, "p_wash_staff" "text" DEFAULT NULL::"text", "p_qc_staff" "text" DEFAULT NULL::"text", "p_payment_method" "text" DEFAULT NULL::"text") RETURNS "public"."treatments"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_pic           text;
  v_item          jsonb;
  v_quantity      integer;
  v_service       public.services;
  v_shelf         public.shelf_items;
  v_unit_price    numeric;
  v_lines         jsonb := '[]'::jsonb;
  v_subtotal      numeric := 0;
  v_discount      numeric;
  v_total         numeric;
  v_code          text;
  v_treatment     public.treatments;
  v_attempt       integer;
  v_wash          text := nullif(btrim(p_wash_staff), '');
  v_qc            text := nullif(btrim(p_qc_staff), '');
  v_needs_vehicle boolean := false;
begin
  select full_name into v_pic
    from public.profiles
   where id = auth.uid() and is_active;
  if not found then
    raise exception 'Akun tidak aktif — hubungi admin';
  end if;

  if p_price_mode is null or p_price_mode not in ('promo', 'normal') then
    raise exception 'Mode harga tidak valid';
  end if;
  if p_payment_method is not null and p_payment_method not in ('cash', 'qris', 'transfer') then
    raise exception 'Metode pembayaran tidak valid';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Pilih minimal satu layanan atau barang';
  end if;

  for v_item in select * from jsonb_array_elements(p_items) loop
    v_quantity := (v_item->>'quantity')::integer;
    if v_quantity is null or v_quantity <= 0 then
      raise exception 'Jumlah item tidak valid';
    end if;

    if v_item ? 'service_id' and not (v_item ? 'shelf_item_id') then
      select * into v_service from public.services
       where id = (v_item->>'service_id')::bigint;
      if not found then
        raise exception 'Layanan tidak ditemukan';
      end if;
      if coalesce(v_service.requires_vehicle, true) then
        v_needs_vehicle := true;
      end if;
      v_unit_price := case
        when p_price_mode = 'promo'
         and v_service.promo_price is not null
         and v_service.promo_price < v_service.price
        then v_service.promo_price
        else v_service.price
      end;
      v_lines := v_lines || jsonb_build_object(
        'service_name', v_service.name,
        'unit_price', v_unit_price,
        'normal_unit_price', v_service.price,
        'quantity', v_quantity,
        'shelf_item_id', null
      );

    elsif v_item ? 'shelf_item_id' and not (v_item ? 'service_id') then
      select * into v_shelf from public.shelf_items
       where id = (v_item->>'shelf_item_id')::bigint and is_active;
      if not found then
        raise exception 'Barang tidak ditemukan';
      end if;
      v_unit_price := v_shelf.price;
      v_lines := v_lines || jsonb_build_object(
        'service_name', v_shelf.name,
        'unit_price', v_unit_price,
        'normal_unit_price', v_shelf.price,
        'quantity', v_quantity,
        'shelf_item_id', v_shelf.id
      );

    else
      raise exception 'Item tidak valid';
    end if;

    v_subtotal := v_subtotal + v_unit_price * v_quantity;
  end loop;

  if v_needs_vehicle then
    if nullif(btrim(p_plate_number), '') is null then
      raise exception 'Nomor plat wajib diisi';
    end if;
    if nullif(btrim(p_treatment_type), '') is null then
      raise exception 'Merek kendaraan wajib diisi';
    end if;
  end if;

  v_discount := coalesce(p_discount, 0);
  if v_discount < 0 or v_discount > v_subtotal then
    raise exception 'Diskon tidak valid';
  end if;
  v_total := v_subtotal - v_discount;

  for v_attempt in 1..5 loop
    v_code := 'ND' || to_char(now() at time zone 'Asia/Jakarta', 'YYMMDD')
              || '-' || (1000 + floor(random() * 9000))::integer;
    begin
      insert into public.treatments (
        treatment_code, customer_name, customer_phone, plate_number,
        treatment_type, pic, status, notes, subtotal, discount, total,
        wash_staff, qc_staff
      ) values (
        v_code, nullif(btrim(p_customer_name), ''), nullif(btrim(p_customer_phone), ''),
        nullif(upper(btrim(p_plate_number)), ''),
        nullif(btrim(p_treatment_type), ''), v_pic,
        case when p_payment_method is null then 'created' else 'paid' end,
        nullif(btrim(p_notes), ''), v_subtotal, v_discount, v_total,
        v_wash, v_qc
      )
      returning * into v_treatment;
      exit;
    exception when unique_violation then
      if v_attempt = 5 then
        raise;
      end if;
    end;
  end loop;

  insert into public.treatment_items (
    treatment_id, service_name, unit_price, normal_unit_price, quantity, subtotal,
    shelf_item_id
  )
  select v_treatment.id,
         line->>'service_name',
         (line->>'unit_price')::numeric,
         (line->>'normal_unit_price')::numeric,
         (line->>'quantity')::integer,
         (line->>'unit_price')::numeric * (line->>'quantity')::integer,
         (line->>'shelf_item_id')::bigint
    from jsonb_array_elements(v_lines) as line;

  insert into public.treatment_logs (treatment_id, action)
  values (v_treatment.id, 'status changed to created');
  if v_wash is not null then
    insert into public.treatment_logs (treatment_id, action)
    values (v_treatment.id, 'wash staff assigned: ' || v_wash);
  end if;
  if v_qc is not null then
    insert into public.treatment_logs (treatment_id, action)
    values (v_treatment.id, 'qc staff assigned: ' || v_qc);
  end if;

  if p_payment_method is not null then
    insert into public.payments (treatment_id, amount, payment_method)
    values (v_treatment.id, v_total, p_payment_method);
    insert into public.treatment_logs (treatment_id, action)
    values (v_treatment.id, 'status changed to paid');
  end if;

  return v_treatment;
end;
$$;


--
-- Name: delete_cash_expense(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."delete_cash_expense"("p_id" bigint) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_date date;
begin
  if not public.is_supervisor() then
    raise exception 'Hanya supervisor yang bisa menghapus pengeluaran';
  end if;

  select business_date into v_date from public.cash_expenses where id = p_id;
  if not found then
    raise exception 'Pengeluaran tidak ditemukan';
  end if;
  if public.is_cash_day_closed(v_date) then
    raise exception 'Hari ini sudah ditutup';
  end if;

  delete from public.cash_expenses where id = p_id;
end;
$$;


--
-- Name: end_sessions_on_deactivate(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."end_sessions_on_deactivate"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  if old.is_active and not new.is_active then
    delete from auth.sessions where user_id = new.id;
  end if;
  return new;
end;
$$;


--
-- Name: is_active_user(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."is_active_user"() RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  select exists (select 1 from public.profiles where id = auth.uid() and is_active);
$$;


--
-- Name: is_admin(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."is_admin"() RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  select exists (
    select 1 from public.profiles where id = auth.uid() and role = 'admin' and is_active
  );
$$;


--
-- Name: is_cash_day_closed("date"); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."is_cash_day_closed"("p_date" "date") RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  select exists (
    select 1 from public.cash_days
     where business_date = p_date and closed_at is not null
  );
$$;


--
-- Name: is_supervisor(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."is_supervisor"() RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role in ('supervisor', 'admin') and is_active
  );
$$;


--
-- Name: kasbon_balance("uuid"); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."kasbon_balance"("p_profile_id" "uuid") RETURNS numeric
    LANGUAGE "sql" STABLE
    SET "search_path" TO 'public'
    AS $$
  select coalesce(sum(case when type in ('saldo_awal', 'pinjam') then amount else -amount end), 0)
    from public.kasbon_entries
   where profile_id = p_profile_id;
$$;


--
-- Name: pay_wage("uuid", "date", numeric, "text"); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."pay_wage"("p_profile_id" "uuid", "p_date" "date", "p_amount" numeric, "p_channel" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_today date := ((now() at time zone 'Asia/Jakarta') - interval '4 hours')::date;
begin
  if not public.is_supervisor() then
    raise exception 'Hanya supervisor yang bisa mencatat pembayaran upah';
  end if;
  if p_profile_id is null or p_date is null or p_channel not in ('cash', 'transfer') then
    raise exception 'Data pembayaran upah tidak lengkap';
  end if;
  if p_amount is null or p_amount <= 0 or p_amount <> round(p_amount) then
    raise exception 'Jumlah harus bilangan Rupiah lebih dari nol';
  end if;
  if p_date > v_today then
    raise exception 'Tanggal tidak boleh di masa depan';
  end if;
  if public.is_cash_day_closed(p_date) then
    raise exception 'Hari ini sudah ditutup';
  end if;

  perform 1 from public.profiles where id = p_profile_id for update;
  if not found then
    raise exception 'Staf tidak ditemukan';
  end if;

  delete from public.cash_expenses
   where business_date = p_date and category = 'gaji' and profile_id = p_profile_id;

  insert into public.cash_expenses (business_date, channel, category, profile_id, amount)
  values (p_date, p_channel, 'gaji', p_profile_id, p_amount);
end;
$$;


--
-- Name: protect_treatment_direct_updates(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."protect_treatment_direct_updates"() RETURNS "trigger"
    LANGUAGE "plpgsql"
    SET "search_path" TO 'public'
    AS $$
begin
  if current_user <> 'authenticated' then
    return new;
  end if;

  if old.status in ('closed', 'voided') then
    raise exception 'Transaksi yang sudah ditutup atau dibatalkan tidak bisa diubah'
      using errcode = 'check_violation';
  end if;

  if (to_jsonb(new) - array['status', 'wash_staff', 'qc_staff', 'updated_at'])
     is distinct from
     (to_jsonb(old) - array['status', 'wash_staff', 'qc_staff', 'updated_at']) then
    raise exception 'Hanya status dan petugas yang bisa diubah'
      using errcode = 'check_violation';
  end if;

  if new.status is distinct from old.status then
    if new.status not in ('paid', 'diproses', 'qc', 'selesai', 'closed', 'voided') then
      raise exception 'Status tidak valid' using errcode = 'check_violation';
    end if;

    if new.status = 'paid'
       and not exists (select 1 from payments where treatment_id = new.id) then
      raise exception 'Pembayaran belum dicatat' using errcode = 'check_violation';
    end if;

    if new.status = 'voided'
       and exists (select 1 from payments where treatment_id = new.id) then
      raise exception 'Transaksi yang sudah dibayar tidak bisa dibatalkan'
        using errcode = 'check_violation';
    end if;

    if new.status = 'selesai'
       and (nullif(btrim(new.wash_staff), '') is null or nullif(btrim(new.qc_staff), '') is null) then
      raise exception 'Petugas cuci dan petugas QC wajib diisi sebelum transaksi diselesaikan'
        using errcode = 'check_violation';
    end if;
  end if;

  return new;
end;
$$;


--
-- Name: payments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."payments" (
    "id" bigint NOT NULL,
    "treatment_id" bigint,
    "amount" numeric(12,2) NOT NULL,
    "payment_method" "text" NOT NULL,
    "proof_url" "text",
    "paid_at" timestamp with time zone DEFAULT "now"()
);


--
-- Name: record_payment(bigint, "text"); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."record_payment"("p_treatment_id" bigint, "p_payment_method" "text") RETURNS "public"."payments"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_treatment public.treatments;
  v_payment   public.payments;
begin
  if not public.is_active_user() then
    raise exception 'Akun tidak aktif — hubungi admin';
  end if;

  if p_payment_method is null or p_payment_method not in ('cash', 'qris', 'transfer') then
    raise exception 'Metode pembayaran tidak valid';
  end if;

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
$$;


--
-- Name: reopen_cash_day("date"); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."reopen_cash_day"("p_date" "date") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  if not public.is_admin() then
    raise exception 'Hanya admin yang bisa membuka kembali hari yang sudah ditutup';
  end if;
  if not public.is_cash_day_closed(p_date) then
    raise exception 'Hari ini belum ditutup';
  end if;

  update public.cash_days
     set closed_at = null, closed_by = null, cash_income = null, noncash_income = null,
         expected_cash = null, counted_cash = null, difference = null, updated_at = now()
   where business_date = p_date;
end;
$$;


--
-- Name: require_promo_proof_to_close(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."require_promo_proof_to_close"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  if new.status is distinct from 'closed' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status = 'closed' then
    return new;
  end if;

  if new.requires_promo_proof
     and public.treatment_has_promo(new.id)
     and not exists (
       select 1 from public.photos
        where treatment_id = new.id and photo_type = 'bukti_promo'
     ) then
    raise exception 'Bukti promo belum diunggah — transaksi belum bisa ditutup'
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;


--
-- Name: require_verified_payment_to_close(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."require_verified_payment_to_close"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  latest record;
begin
  if new.status is distinct from 'closed' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status = 'closed' then
    return new; -- already closed; other column edits are not this trigger's concern
  end if;

  select payment_method, proof_url
    into latest
    from payments
   where treatment_id = new.id
   order by paid_at desc nulls last, id desc
   limit 1;

  if not found then
    raise exception 'Pembayaran belum dicatat — transaksi belum bisa ditutup'
      using errcode = 'check_violation';
  end if;

  if latest.payment_method in ('qris', 'transfer') and latest.proof_url is null then
    raise exception 'Bukti pembayaran belum diunggah — transaksi belum bisa ditutup'
      using errcode = 'check_violation';
  end if;

  return new;
end;
$$;


--
-- Name: restore_shelf_stock(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."restore_shelf_stock"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  if new.status = 'voided' and old.status is distinct from 'voided' then
    update public.shelf_items s
       set stock = s.stock + ti.quantity
      from public.treatment_items ti
     where ti.treatment_id = new.id
       and ti.shelf_item_id = s.id;
  end if;

  return new;
end;
$$;


--
-- Name: set_attendance("uuid", "date", boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."set_attendance"("p_profile_id" "uuid", "p_date" "date", "p_present" boolean) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_today     date := ((now() at time zone 'Asia/Jakarta') - interval '4 hours')::date;
  v_allowance numeric;
begin
  if not public.is_supervisor() then
    raise exception 'Hanya supervisor yang bisa mencatat kehadiran';
  end if;
  if p_profile_id is null or p_date is null or p_present is null then
    raise exception 'Data kehadiran tidak lengkap';
  end if;
  if p_date > v_today then
    raise exception 'Tanggal tidak boleh di masa depan';
  end if;
  if public.is_cash_day_closed(p_date) then
    raise exception 'Hari ini sudah ditutup';
  end if;

  if p_present then
    if not exists (
      select 1 from public.profiles where id = p_profile_id and is_active
    ) then
      raise exception 'Staf tidak ditemukan atau tidak aktif';
    end if;

    select value into v_allowance from public.wage_settings where key = 'meal_allowance';

    insert into public.attendance (profile_id, attendance_date, meal_allowance)
    values (p_profile_id, p_date, coalesce(v_allowance, 0))
    on conflict (profile_id, attendance_date) do nothing;
  else
    delete from public.attendance
     where profile_id = p_profile_id and attendance_date = p_date;
  end if;
end;
$$;


--
-- Name: set_kasbon_repay_percent(numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."set_kasbon_repay_percent"("p_percent" numeric) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  if not public.is_supervisor() then
    raise exception 'Hanya supervisor yang bisa mengubah persentase cicilan';
  end if;
  if p_percent is null or p_percent < 0 or p_percent > 100 then
    raise exception 'Persentase harus antara 0 dan 100';
  end if;

  update public.wage_settings
     set value = round(p_percent), updated_at = now()
   where key = 'kasbon_repay_percent';
end;
$$;


--
-- Name: set_kasbon_repayment("uuid", "date", numeric, boolean, "text"); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."set_kasbon_repayment"("p_profile_id" "uuid", "p_date" "date", "p_amount" numeric, "p_override" boolean DEFAULT false, "p_reason" "text" DEFAULT NULL::"text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_today    date := ((now() at time zone 'Asia/Jakarta') - interval '4 hours')::date;
  v_existing numeric;
  v_available numeric;
  v_reason   text := nullif(btrim(p_reason), '');
begin
  if not public.is_supervisor() then
    raise exception 'Hanya supervisor yang bisa mencatat cicilan kasbon';
  end if;
  if p_profile_id is null or p_date is null or p_amount is null then
    raise exception 'Data cicilan tidak lengkap';
  end if;
  if p_amount < 0 or p_amount <> round(p_amount) then
    raise exception 'Cicilan harus bilangan Rupiah, minimal nol';
  end if;
  if p_date > v_today then
    raise exception 'Tanggal tidak boleh di masa depan';
  end if;
  if public.is_cash_day_closed(p_date) then
    raise exception 'Hari ini sudah ditutup';
  end if;

  perform 1 from public.profiles where id = p_profile_id for update;
  if not found then
    raise exception 'Staf tidak ditemukan';
  end if;

  select amount into v_existing
    from public.kasbon_entries
   where profile_id = p_profile_id and entry_date = p_date and type = 'bayar';

  v_available := public.kasbon_balance(p_profile_id) + coalesce(v_existing, 0);
  if p_amount > v_available then
    raise exception 'Cicilan melebihi sisa kasbon';
  end if;
  if p_amount > 0 and coalesce(p_override, false) and v_reason is null then
    raise exception 'Alasan wajib diisi jika cicilan melebihi saran';
  end if;

  delete from public.kasbon_entries
   where profile_id = p_profile_id and entry_date = p_date and type = 'bayar';

  if p_amount > 0 then
    insert into public.kasbon_entries (profile_id, entry_date, type, amount, note)
    values (
      p_profile_id, p_date, 'bayar', p_amount,
      case when coalesce(p_override, false) then 'Melebihi saran: ' || v_reason end
    );
  end if;
end;
$$;


--
-- Name: set_meal_allowance(numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."set_meal_allowance"("p_amount" numeric) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  if not public.is_supervisor() then
    raise exception 'Hanya supervisor yang bisa mengubah uang makan';
  end if;
  if p_amount is null or p_amount < 0 then
    raise exception 'Uang makan tidak valid';
  end if;

  update public.wage_settings
     set value = round(p_amount), updated_at = now()
   where key = 'meal_allowance';
end;
$$;


--
-- Name: set_opening_cash("date", numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."set_opening_cash"("p_date" "date", "p_amount" numeric) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_today date := ((now() at time zone 'Asia/Jakarta') - interval '4 hours')::date;
begin
  if not public.is_supervisor() then
    raise exception 'Hanya supervisor yang bisa mengubah modal awal kas';
  end if;
  if p_date is null or p_amount is null or p_amount < 0 or p_amount <> round(p_amount) then
    raise exception 'Modal awal harus bilangan Rupiah, minimal nol';
  end if;
  if p_date > v_today then
    raise exception 'Tanggal tidak boleh di masa depan';
  end if;
  if public.is_cash_day_closed(p_date) then
    raise exception 'Hari ini sudah ditutup';
  end if;

  insert into public.cash_days (business_date, opening_cash)
  values (p_date, p_amount)
  on conflict (business_date)
  do update set opening_cash = excluded.opening_cash, updated_at = now();
end;
$$;


--
-- Name: set_service_prices(bigint, numeric, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."set_service_prices"("p_service_id" bigint, "p_price" numeric, "p_promo_price" numeric) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  -- is_supervisor() admits admins and requires an active profile (014)
  if not public.is_supervisor() then
    raise exception 'Hanya supervisor yang bisa mengubah harga layanan';
  end if;

  if p_price is null or p_price <= 0 then
    raise exception 'Harga normal harus lebih dari nol';
  end if;

  if p_promo_price is not null and (p_promo_price <= 0 or p_promo_price >= p_price) then
    raise exception 'Harga promo harus lebih dari nol dan lebih kecil dari harga normal';
  end if;

  update public.services
     set price = p_price,
         promo_price = p_promo_price
   where id = p_service_id;

  if not found then
    raise exception 'Layanan tidak ditemukan';
  end if;
end;
$$;


--
-- Name: set_service_promo_price(bigint, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."set_service_promo_price"("p_service_id" bigint, "p_promo_price" numeric) RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare
  v_price numeric;
begin
  if not public.is_supervisor() then
    raise exception 'Hanya supervisor yang bisa mengubah harga promo';
  end if;

  select price into v_price from public.services where id = p_service_id;
  if not found then
    raise exception 'Layanan tidak ditemukan';
  end if;

  if p_promo_price is not null and (p_promo_price <= 0 or p_promo_price >= v_price) then
    raise exception 'Harga promo harus lebih dari nol dan lebih kecil dari harga normal';
  end if;

  update public.services set promo_price = p_promo_price where id = p_service_id;
end;
$$;


--
-- Name: treatment_has_promo(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."treatment_has_promo"("p_treatment_id" bigint) RETURNS boolean
    LANGUAGE "sql" STABLE SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
  select exists (
    select 1
      from public.treatment_items
     where treatment_id = p_treatment_id
       and shelf_item_id is null
       and normal_unit_price is not null
       and unit_price < normal_unit_price
  );
$$;


--
-- Name: wage_adjustments_block_closed_day(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION "public"."wage_adjustments_block_closed_day"() RETURNS "trigger"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  if public.is_cash_day_closed(coalesce(new.adjustment_date, old.adjustment_date)) then
    raise exception 'Hari ini sudah ditutup';
  end if;
  return coalesce(new, old);
end;
$$;


--
-- Name: profiles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."profiles" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "full_name" "text",
    "role" "text" DEFAULT 'staff'::"text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "phone" "text",
    "is_active" boolean DEFAULT true NOT NULL,
    "username" "text",
    "shift_start" smallint DEFAULT 7 NOT NULL,
    "shift_end" smallint DEFAULT 4 NOT NULL,
    CONSTRAINT "profiles_role_check" CHECK (("role" = ANY (ARRAY['staff'::"text", 'supervisor'::"text", 'admin'::"text"]))),
    CONSTRAINT "profiles_shift_end_check" CHECK ((("shift_end" >= 0) AND ("shift_end" <= 23))),
    CONSTRAINT "profiles_shift_start_check" CHECK ((("shift_start" >= 0) AND ("shift_start" <= 23)))
);


--
-- Name: active_staff_names; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW "public"."active_staff_names" AS
 SELECT "id",
    "full_name"
   FROM "public"."profiles"
  WHERE (("is_active" = true) AND "public"."is_active_user"());


--
-- Name: attendance; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."attendance" (
    "id" bigint NOT NULL,
    "profile_id" "uuid" NOT NULL,
    "attendance_date" "date" NOT NULL,
    "meal_allowance" numeric NOT NULL,
    "recorded_by" "uuid" DEFAULT "auth"."uid"(),
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "attendance_meal_allowance_check" CHECK (("meal_allowance" >= (0)::numeric))
);


--
-- Name: attendance_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE "public"."attendance" ALTER COLUMN "id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "public"."attendance_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: cash_days; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."cash_days" (
    "business_date" "date" NOT NULL,
    "opening_cash" numeric DEFAULT 0 NOT NULL,
    "closed_at" timestamp with time zone,
    "closed_by" "uuid",
    "cash_income" numeric,
    "noncash_income" numeric,
    "expected_cash" numeric,
    "counted_cash" numeric,
    "difference" numeric,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "cash_days_counted_cash_check" CHECK ((("counted_cash" IS NULL) OR ("counted_cash" >= (0)::numeric))),
    CONSTRAINT "cash_days_opening_cash_check" CHECK ((("opening_cash" >= (0)::numeric) AND ("opening_cash" = "round"("opening_cash"))))
);


--
-- Name: cash_expenses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."cash_expenses" (
    "id" bigint NOT NULL,
    "business_date" "date" NOT NULL,
    "channel" "text" NOT NULL,
    "category" "text" NOT NULL,
    "profile_id" "uuid",
    "amount" numeric NOT NULL,
    "note" "text",
    "created_by" "uuid" DEFAULT "auth"."uid"(),
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "cash_expenses_amount_check" CHECK ((("amount" > (0)::numeric) AND ("amount" = "round"("amount")))),
    CONSTRAINT "cash_expenses_category_check" CHECK (("category" = ANY (ARRAY['gaji'::"text", 'operasional'::"text", 'lain'::"text"]))),
    CONSTRAINT "cash_expenses_channel_check" CHECK (("channel" = ANY (ARRAY['cash'::"text", 'transfer'::"text"]))),
    CONSTRAINT "cash_expenses_check" CHECK ((("category" = 'gaji'::"text") = ("profile_id" IS NOT NULL)))
);


--
-- Name: cash_expenses_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE "public"."cash_expenses" ALTER COLUMN "id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "public"."cash_expenses_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: kasbon_entries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."kasbon_entries" (
    "id" bigint NOT NULL,
    "profile_id" "uuid" NOT NULL,
    "entry_date" "date" NOT NULL,
    "type" "text" NOT NULL,
    "amount" numeric NOT NULL,
    "note" "text",
    "recorded_by" "uuid" DEFAULT "auth"."uid"(),
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    "channel" "text",
    CONSTRAINT "kasbon_channel_only_for_loans" CHECK ((("type" = 'pinjam'::"text") = ("channel" IS NOT NULL))),
    CONSTRAINT "kasbon_entries_amount_check" CHECK ((("amount" > (0)::numeric) AND ("amount" = "round"("amount")))),
    CONSTRAINT "kasbon_entries_channel_check" CHECK (("channel" = ANY (ARRAY['cash'::"text", 'transfer'::"text"]))),
    CONSTRAINT "kasbon_entries_type_check" CHECK (("type" = ANY (ARRAY['saldo_awal'::"text", 'pinjam'::"text", 'bayar'::"text", 'koreksi'::"text"])))
);


--
-- Name: kasbon_entries_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE "public"."kasbon_entries" ALTER COLUMN "id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "public"."kasbon_entries_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: payments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE "public"."payments" ALTER COLUMN "id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "public"."payments_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: photos; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."photos" (
    "id" bigint NOT NULL,
    "treatment_id" bigint,
    "image_url" "text" NOT NULL,
    "photo_type" "text" NOT NULL,
    "uploaded_at" timestamp with time zone DEFAULT "now"()
);


--
-- Name: photos_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE "public"."photos" ALTER COLUMN "id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "public"."photos_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: service_wage_rates; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."service_wage_rates" (
    "service_id" bigint NOT NULL,
    "wage_amount" numeric DEFAULT 0 NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "service_wage_rates_wage_amount_check" CHECK (("wage_amount" >= (0)::numeric))
);


--
-- Name: services; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."services" (
    "id" bigint NOT NULL,
    "name" "text" NOT NULL,
    "price" numeric(12,2) NOT NULL,
    "requires_vehicle" boolean DEFAULT true NOT NULL,
    "promo_price" numeric,
    "sort_order" integer DEFAULT 0 NOT NULL,
    CONSTRAINT "services_promo_price_check" CHECK ((("promo_price" IS NULL) OR ("promo_price" > (0)::numeric)))
);


--
-- Name: services_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE "public"."services" ALTER COLUMN "id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "public"."services_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: shelf_items_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE "public"."shelf_items" ALTER COLUMN "id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "public"."shelf_items_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: treatment_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."treatment_items" (
    "id" bigint NOT NULL,
    "treatment_id" bigint NOT NULL,
    "service_name" "text" NOT NULL,
    "unit_price" numeric NOT NULL,
    "quantity" integer DEFAULT 1 NOT NULL,
    "subtotal" numeric NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"(),
    "shelf_item_id" bigint,
    "normal_unit_price" numeric,
    CONSTRAINT "treatment_items_normal_unit_price_check" CHECK ((("normal_unit_price" IS NULL) OR ("normal_unit_price" >= (0)::numeric))),
    CONSTRAINT "treatment_items_quantity_check" CHECK (("quantity" > 0))
);


--
-- Name: treatment_items_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE "public"."treatment_items" ALTER COLUMN "id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "public"."treatment_items_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: treatment_logs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."treatment_logs" (
    "id" bigint NOT NULL,
    "treatment_id" bigint,
    "action" "text" NOT NULL,
    "created_at" timestamp with time zone DEFAULT "now"()
);


--
-- Name: treatment_logs_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE "public"."treatment_logs" ALTER COLUMN "id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "public"."treatment_logs_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: treatment_summary; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW "public"."treatment_summary" AS
SELECT
    NULL::bigint AS "id",
    NULL::"text" AS "treatment_code",
    NULL::"text" AS "customer_name",
    NULL::"text" AS "plate_number",
    NULL::"text" AS "treatment_type",
    NULL::"text" AS "pic",
    NULL::"text" AS "status",
    NULL::"text" AS "notes",
    NULL::numeric AS "subtotal",
    NULL::numeric AS "discount",
    NULL::numeric AS "total",
    NULL::timestamp with time zone AS "created_at",
    NULL::timestamp with time zone AS "updated_at",
    NULL::"text" AS "staff_name",
    NULL::"text" AS "payment_method",
    NULL::numeric(12,2) AS "amount_paid",
    NULL::"text" AS "proof_url",
    NULL::timestamp with time zone AS "paid_at",
    NULL::json AS "items";


--
-- Name: treatments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE "public"."treatments" ALTER COLUMN "id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "public"."treatments_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: wage_adjustments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."wage_adjustments" (
    "id" bigint NOT NULL,
    "profile_id" "uuid" NOT NULL,
    "adjustment_date" "date" DEFAULT CURRENT_DATE NOT NULL,
    "type" "text" NOT NULL,
    "amount" numeric NOT NULL,
    "reason" "text",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "wage_adjustments_amount_check" CHECK (("amount" > (0)::numeric)),
    CONSTRAINT "wage_adjustments_type_check" CHECK (("type" = ANY (ARRAY['bonus'::"text", 'deduction'::"text"])))
);


--
-- Name: wage_adjustments_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE "public"."wage_adjustments" ALTER COLUMN "id" ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME "public"."wage_adjustments_id_seq"
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: wage_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE "public"."wage_settings" (
    "key" "text" NOT NULL,
    "value" numeric NOT NULL,
    "updated_at" timestamp with time zone DEFAULT "now"() NOT NULL,
    CONSTRAINT "wage_settings_key_check" CHECK (("key" = ANY (ARRAY['meal_allowance'::"text", 'kasbon_repay_percent'::"text"]))),
    CONSTRAINT "wage_settings_value_check" CHECK (("value" >= (0)::numeric))
);


--
-- Name: attendance attendance_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."attendance"
    ADD CONSTRAINT "attendance_pkey" PRIMARY KEY ("id");


--
-- Name: attendance attendance_profile_id_attendance_date_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."attendance"
    ADD CONSTRAINT "attendance_profile_id_attendance_date_key" UNIQUE ("profile_id", "attendance_date");


--
-- Name: cash_days cash_days_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."cash_days"
    ADD CONSTRAINT "cash_days_pkey" PRIMARY KEY ("business_date");


--
-- Name: cash_expenses cash_expenses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."cash_expenses"
    ADD CONSTRAINT "cash_expenses_pkey" PRIMARY KEY ("id");


--
-- Name: kasbon_entries kasbon_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."kasbon_entries"
    ADD CONSTRAINT "kasbon_entries_pkey" PRIMARY KEY ("id");


--
-- Name: payments payments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."payments"
    ADD CONSTRAINT "payments_pkey" PRIMARY KEY ("id");


--
-- Name: photos photos_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."photos"
    ADD CONSTRAINT "photos_pkey" PRIMARY KEY ("id");


--
-- Name: profiles profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_pkey" PRIMARY KEY ("id");


--
-- Name: profiles profiles_username_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."profiles"
    ADD CONSTRAINT "profiles_username_key" UNIQUE ("username");


--
-- Name: service_wage_rates service_wage_rates_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."service_wage_rates"
    ADD CONSTRAINT "service_wage_rates_pkey" PRIMARY KEY ("service_id");


--
-- Name: services services_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."services"
    ADD CONSTRAINT "services_pkey" PRIMARY KEY ("id");


--
-- Name: shelf_items shelf_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."shelf_items"
    ADD CONSTRAINT "shelf_items_pkey" PRIMARY KEY ("id");


--
-- Name: treatment_items treatment_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."treatment_items"
    ADD CONSTRAINT "treatment_items_pkey" PRIMARY KEY ("id");


--
-- Name: treatment_logs treatment_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."treatment_logs"
    ADD CONSTRAINT "treatment_logs_pkey" PRIMARY KEY ("id");


--
-- Name: treatments treatments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."treatments"
    ADD CONSTRAINT "treatments_pkey" PRIMARY KEY ("id");


--
-- Name: treatments treatments_treatment_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."treatments"
    ADD CONSTRAINT "treatments_treatment_code_key" UNIQUE ("treatment_code");


--
-- Name: wage_adjustments wage_adjustments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."wage_adjustments"
    ADD CONSTRAINT "wage_adjustments_pkey" PRIMARY KEY ("id");


--
-- Name: wage_settings wage_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."wage_settings"
    ADD CONSTRAINT "wage_settings_pkey" PRIMARY KEY ("key");


--
-- Name: cash_expenses_date_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "cash_expenses_date_idx" ON "public"."cash_expenses" USING "btree" ("business_date");


--
-- Name: cash_one_wage_payout_per_day; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX "cash_one_wage_payout_per_day" ON "public"."cash_expenses" USING "btree" ("business_date", "profile_id") WHERE ("category" = 'gaji'::"text");


--
-- Name: kasbon_entries_profile_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "kasbon_entries_profile_idx" ON "public"."kasbon_entries" USING "btree" ("profile_id", "entry_date");


--
-- Name: kasbon_one_repayment_per_day; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX "kasbon_one_repayment_per_day" ON "public"."kasbon_entries" USING "btree" ("profile_id", "entry_date") WHERE ("type" = 'bayar'::"text");


--
-- Name: payments_treatment_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "payments_treatment_id_idx" ON "public"."payments" USING "btree" ("treatment_id");


--
-- Name: photos_treatment_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "photos_treatment_id_idx" ON "public"."photos" USING "btree" ("treatment_id");


--
-- Name: treatment_items_shelf_item_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "treatment_items_shelf_item_id_idx" ON "public"."treatment_items" USING "btree" ("shelf_item_id");


--
-- Name: treatment_items_treatment_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "treatment_items_treatment_id_idx" ON "public"."treatment_items" USING "btree" ("treatment_id");


--
-- Name: treatment_logs_treatment_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "treatment_logs_treatment_id_idx" ON "public"."treatment_logs" USING "btree" ("treatment_id");


--
-- Name: wage_adjustments_profile_date_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX "wage_adjustments_profile_date_idx" ON "public"."wage_adjustments" USING "btree" ("profile_id", "adjustment_date");


--
-- Name: treatment_summary _RETURN; Type: RULE; Schema: public; Owner: -
--

CREATE OR REPLACE VIEW "public"."treatment_summary" AS
 SELECT "t"."id",
    "t"."treatment_code",
    "t"."customer_name",
    "t"."plate_number",
    "t"."treatment_type",
    "t"."pic",
    "t"."status",
    "t"."notes",
    "t"."subtotal",
    "t"."discount",
    "t"."total",
    "t"."created_at",
    "t"."updated_at",
    "p"."full_name" AS "staff_name",
    "pay"."payment_method",
    "pay"."amount" AS "amount_paid",
    "pay"."proof_url",
    "pay"."paid_at",
    "json_agg"("json_build_object"('service_name', "ti"."service_name", 'unit_price', "ti"."unit_price", 'quantity', "ti"."quantity", 'subtotal', "ti"."subtotal") ORDER BY "ti"."service_name") FILTER (WHERE ("ti"."id" IS NOT NULL)) AS "items"
   FROM ((("public"."treatments" "t"
     LEFT JOIN "public"."profiles" "p" ON (("p"."id" = "auth"."uid"())))
     LEFT JOIN "public"."payments" "pay" ON (("pay"."treatment_id" = "t"."id")))
     LEFT JOIN "public"."treatment_items" "ti" ON (("ti"."treatment_id" = "t"."id")))
  WHERE "public"."is_active_user"()
  GROUP BY "t"."id", "p"."full_name", "pay"."payment_method", "pay"."amount", "pay"."proof_url", "pay"."paid_at";


--
-- Name: profiles profiles_end_sessions_on_deactivate; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER "profiles_end_sessions_on_deactivate" AFTER UPDATE OF "is_active" ON "public"."profiles" FOR EACH ROW EXECUTE FUNCTION "public"."end_sessions_on_deactivate"();


--
-- Name: treatment_items treatment_items_consume_stock; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER "treatment_items_consume_stock" AFTER INSERT ON "public"."treatment_items" FOR EACH ROW EXECUTE FUNCTION "public"."consume_shelf_stock"();


--
-- Name: treatments treatments_protect_direct_updates; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER "treatments_protect_direct_updates" BEFORE UPDATE ON "public"."treatments" FOR EACH ROW EXECUTE FUNCTION "public"."protect_treatment_direct_updates"();


--
-- Name: treatments treatments_require_promo_proof; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER "treatments_require_promo_proof" BEFORE INSERT OR UPDATE OF "status" ON "public"."treatments" FOR EACH ROW EXECUTE FUNCTION "public"."require_promo_proof_to_close"();


--
-- Name: treatments treatments_require_verified_payment; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER "treatments_require_verified_payment" BEFORE INSERT OR UPDATE OF "status" ON "public"."treatments" FOR EACH ROW EXECUTE FUNCTION "public"."require_verified_payment_to_close"();


--
-- Name: treatments treatments_restore_stock; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER "treatments_restore_stock" AFTER UPDATE ON "public"."treatments" FOR EACH ROW EXECUTE FUNCTION "public"."restore_shelf_stock"();


--
-- Name: wage_adjustments wage_adjustments_block_closed_day; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER "wage_adjustments_block_closed_day" BEFORE INSERT OR DELETE OR UPDATE ON "public"."wage_adjustments" FOR EACH ROW EXECUTE FUNCTION "public"."wage_adjustments_block_closed_day"();


--
-- Name: attendance attendance_profile_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."attendance"
    ADD CONSTRAINT "attendance_profile_id_fkey" FOREIGN KEY ("profile_id") REFERENCES "public"."profiles"("id") ON UPDATE CASCADE;


--
-- Name: cash_expenses cash_expenses_profile_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."cash_expenses"
    ADD CONSTRAINT "cash_expenses_profile_id_fkey" FOREIGN KEY ("profile_id") REFERENCES "public"."profiles"("id") ON UPDATE CASCADE;


--
-- Name: kasbon_entries kasbon_entries_profile_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."kasbon_entries"
    ADD CONSTRAINT "kasbon_entries_profile_id_fkey" FOREIGN KEY ("profile_id") REFERENCES "public"."profiles"("id") ON UPDATE CASCADE;


--
-- Name: payments payments_treatment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."payments"
    ADD CONSTRAINT "payments_treatment_id_fkey" FOREIGN KEY ("treatment_id") REFERENCES "public"."treatments"("id") ON DELETE CASCADE;


--
-- Name: photos photos_treatment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."photos"
    ADD CONSTRAINT "photos_treatment_id_fkey" FOREIGN KEY ("treatment_id") REFERENCES "public"."treatments"("id") ON DELETE CASCADE;


--
-- Name: service_wage_rates service_wage_rates_service_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."service_wage_rates"
    ADD CONSTRAINT "service_wage_rates_service_id_fkey" FOREIGN KEY ("service_id") REFERENCES "public"."services"("id") ON DELETE CASCADE;


--
-- Name: treatment_items treatment_items_shelf_item_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."treatment_items"
    ADD CONSTRAINT "treatment_items_shelf_item_id_fkey" FOREIGN KEY ("shelf_item_id") REFERENCES "public"."shelf_items"("id");


--
-- Name: treatment_items treatment_items_treatment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."treatment_items"
    ADD CONSTRAINT "treatment_items_treatment_id_fkey" FOREIGN KEY ("treatment_id") REFERENCES "public"."treatments"("id") ON DELETE CASCADE;


--
-- Name: treatment_logs treatment_logs_treatment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."treatment_logs"
    ADD CONSTRAINT "treatment_logs_treatment_id_fkey" FOREIGN KEY ("treatment_id") REFERENCES "public"."treatments"("id") ON DELETE CASCADE;


--
-- Name: wage_adjustments wage_adjustments_profile_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY "public"."wage_adjustments"
    ADD CONSTRAINT "wage_adjustments_profile_id_fkey" FOREIGN KEY ("profile_id") REFERENCES "public"."profiles"("id") ON DELETE CASCADE;


--
-- Name: services active users can read services; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "active users can read services" ON "public"."services" FOR SELECT TO "authenticated" USING (( SELECT "public"."is_active_user"() AS "is_active_user"));


--
-- Name: shelf_items active users can read shelf items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "active users can read shelf items" ON "public"."shelf_items" FOR SELECT TO "authenticated" USING (( SELECT "public"."is_active_user"() AS "is_active_user"));


--
-- Name: profiles admins can delete profiles; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admins can delete profiles" ON "public"."profiles" FOR DELETE TO "authenticated" USING ("public"."is_admin"());


--
-- Name: profiles admins can insert profiles; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admins can insert profiles" ON "public"."profiles" FOR INSERT TO "authenticated" WITH CHECK ("public"."is_admin"());


--
-- Name: profiles admins can read all profiles; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admins can read all profiles" ON "public"."profiles" FOR SELECT TO "authenticated" USING ("public"."is_admin"());


--
-- Name: profiles admins can update profiles; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admins can update profiles" ON "public"."profiles" FOR UPDATE TO "authenticated" USING ("public"."is_admin"()) WITH CHECK ("public"."is_admin"());


--
-- Name: attendance; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."attendance" ENABLE ROW LEVEL SECURITY;

--
-- Name: cash_days; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."cash_days" ENABLE ROW LEVEL SECURITY;

--
-- Name: cash_expenses; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."cash_expenses" ENABLE ROW LEVEL SECURITY;

--
-- Name: kasbon_entries; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."kasbon_entries" ENABLE ROW LEVEL SECURITY;

--
-- Name: payments; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."payments" ENABLE ROW LEVEL SECURITY;

--
-- Name: payments payments: active users can read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "payments: active users can read" ON "public"."payments" FOR SELECT TO "authenticated" USING (( SELECT "public"."is_active_user"() AS "is_active_user"));


--
-- Name: photos; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."photos" ENABLE ROW LEVEL SECURITY;

--
-- Name: photos photos: active users can read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "photos: active users can read" ON "public"."photos" FOR SELECT TO "authenticated" USING (( SELECT "public"."is_active_user"() AS "is_active_user"));


--
-- Name: profiles; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."profiles" ENABLE ROW LEVEL SECURITY;

--
-- Name: service_wage_rates; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."service_wage_rates" ENABLE ROW LEVEL SECURITY;

--
-- Name: services; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."services" ENABLE ROW LEVEL SECURITY;

--
-- Name: shelf_items; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."shelf_items" ENABLE ROW LEVEL SECURITY;

--
-- Name: wage_adjustments supervisors can delete wage adjustments; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "supervisors can delete wage adjustments" ON "public"."wage_adjustments" FOR DELETE USING ("public"."is_supervisor"());


--
-- Name: service_wage_rates supervisors can insert service wage rates; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "supervisors can insert service wage rates" ON "public"."service_wage_rates" FOR INSERT WITH CHECK ("public"."is_supervisor"());


--
-- Name: shelf_items supervisors can insert shelf items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "supervisors can insert shelf items" ON "public"."shelf_items" FOR INSERT TO "authenticated" WITH CHECK ("public"."is_supervisor"());


--
-- Name: wage_adjustments supervisors can insert wage adjustments; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "supervisors can insert wage adjustments" ON "public"."wage_adjustments" FOR INSERT WITH CHECK ("public"."is_supervisor"());


--
-- Name: attendance supervisors can read attendance; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "supervisors can read attendance" ON "public"."attendance" FOR SELECT USING ("public"."is_supervisor"());


--
-- Name: cash_days supervisors can read cash days; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "supervisors can read cash days" ON "public"."cash_days" FOR SELECT USING ("public"."is_supervisor"());


--
-- Name: cash_expenses supervisors can read cash expenses; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "supervisors can read cash expenses" ON "public"."cash_expenses" FOR SELECT USING ("public"."is_supervisor"());


--
-- Name: kasbon_entries supervisors can read kasbon entries; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "supervisors can read kasbon entries" ON "public"."kasbon_entries" FOR SELECT USING ("public"."is_supervisor"());


--
-- Name: service_wage_rates supervisors can read service wage rates; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "supervisors can read service wage rates" ON "public"."service_wage_rates" FOR SELECT USING ("public"."is_supervisor"());


--
-- Name: wage_adjustments supervisors can read wage adjustments; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "supervisors can read wage adjustments" ON "public"."wage_adjustments" FOR SELECT USING ("public"."is_supervisor"());


--
-- Name: wage_settings supervisors can read wage settings; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "supervisors can read wage settings" ON "public"."wage_settings" FOR SELECT USING ("public"."is_supervisor"());


--
-- Name: service_wage_rates supervisors can update service wage rates; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "supervisors can update service wage rates" ON "public"."service_wage_rates" FOR UPDATE USING ("public"."is_supervisor"()) WITH CHECK ("public"."is_supervisor"());


--
-- Name: shelf_items supervisors can update shelf items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "supervisors can update shelf items" ON "public"."shelf_items" FOR UPDATE TO "authenticated" USING ("public"."is_supervisor"()) WITH CHECK ("public"."is_supervisor"());


--
-- Name: treatment_items; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."treatment_items" ENABLE ROW LEVEL SECURITY;

--
-- Name: treatment_items treatment_items: active users can read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "treatment_items: active users can read" ON "public"."treatment_items" FOR SELECT TO "authenticated" USING (( SELECT "public"."is_active_user"() AS "is_active_user"));


--
-- Name: treatment_logs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."treatment_logs" ENABLE ROW LEVEL SECURITY;

--
-- Name: treatment_logs treatment_logs: active users can insert; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "treatment_logs: active users can insert" ON "public"."treatment_logs" FOR INSERT TO "authenticated" WITH CHECK (( SELECT "public"."is_active_user"() AS "is_active_user"));


--
-- Name: treatment_logs treatment_logs: active users can read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "treatment_logs: active users can read" ON "public"."treatment_logs" FOR SELECT TO "authenticated" USING (( SELECT "public"."is_active_user"() AS "is_active_user"));


--
-- Name: treatments; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."treatments" ENABLE ROW LEVEL SECURITY;

--
-- Name: treatments treatments: active users can read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "treatments: active users can read" ON "public"."treatments" FOR SELECT TO "authenticated" USING (( SELECT "public"."is_active_user"() AS "is_active_user"));


--
-- Name: treatments treatments: active users can update status fields; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "treatments: active users can update status fields" ON "public"."treatments" FOR UPDATE TO "authenticated" USING (( SELECT "public"."is_active_user"() AS "is_active_user")) WITH CHECK (( SELECT "public"."is_active_user"() AS "is_active_user"));


--
-- Name: profiles users can read own profile; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "users can read own profile" ON "public"."profiles" FOR SELECT TO "authenticated" USING (("id" = ( SELECT "auth"."uid"() AS "uid")));


--
-- Name: wage_adjustments; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."wage_adjustments" ENABLE ROW LEVEL SECURITY;

--
-- Name: wage_settings; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE "public"."wage_settings" ENABLE ROW LEVEL SECURITY;

--
-- Name: SCHEMA "public"; Type: ACL; Schema: -; Owner: -
--

GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";


--
-- Name: FUNCTION "add_cash_expense"("p_date" "date", "p_channel" "text", "p_category" "text", "p_amount" numeric, "p_note" "text"); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."add_cash_expense"("p_date" "date", "p_channel" "text", "p_category" "text", "p_amount" numeric, "p_note" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."add_cash_expense"("p_date" "date", "p_channel" "text", "p_category" "text", "p_amount" numeric, "p_note" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."add_cash_expense"("p_date" "date", "p_channel" "text", "p_category" "text", "p_amount" numeric, "p_note" "text") TO "service_role";


--
-- Name: FUNCTION "add_kasbon_entry"("p_profile_id" "uuid", "p_date" "date", "p_type" "text", "p_amount" numeric, "p_note" "text", "p_channel" "text"); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."add_kasbon_entry"("p_profile_id" "uuid", "p_date" "date", "p_type" "text", "p_amount" numeric, "p_note" "text", "p_channel" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."add_kasbon_entry"("p_profile_id" "uuid", "p_date" "date", "p_type" "text", "p_amount" numeric, "p_note" "text", "p_channel" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."add_kasbon_entry"("p_profile_id" "uuid", "p_date" "date", "p_type" "text", "p_amount" numeric, "p_note" "text", "p_channel" "text") TO "service_role";


--
-- Name: TABLE "shelf_items"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE "public"."shelf_items" TO "authenticated";
GRANT ALL ON TABLE "public"."shelf_items" TO "service_role";


--
-- Name: FUNCTION "add_shelf_stock"("item_id" bigint, "amount" integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."add_shelf_stock"("item_id" bigint, "amount" integer) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."add_shelf_stock"("item_id" bigint, "amount" integer) TO "authenticated";
GRANT ALL ON FUNCTION "public"."add_shelf_stock"("item_id" bigint, "amount" integer) TO "service_role";


--
-- Name: FUNCTION "close_cash_day"("p_date" "date", "p_counted_cash" numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."close_cash_day"("p_date" "date", "p_counted_cash" numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."close_cash_day"("p_date" "date", "p_counted_cash" numeric) TO "authenticated";
GRANT ALL ON FUNCTION "public"."close_cash_day"("p_date" "date", "p_counted_cash" numeric) TO "service_role";


--
-- Name: FUNCTION "consume_shelf_stock"(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."consume_shelf_stock"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."consume_shelf_stock"() TO "service_role";


--
-- Name: TABLE "treatments"; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT,INSERT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."treatments" TO "authenticated";
GRANT ALL ON TABLE "public"."treatments" TO "service_role";


--
-- Name: COLUMN "treatments"."status"; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE("status") ON TABLE "public"."treatments" TO "authenticated";


--
-- Name: COLUMN "treatments"."updated_at"; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE("updated_at") ON TABLE "public"."treatments" TO "authenticated";


--
-- Name: COLUMN "treatments"."wash_staff"; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE("wash_staff") ON TABLE "public"."treatments" TO "authenticated";


--
-- Name: COLUMN "treatments"."qc_staff"; Type: ACL; Schema: public; Owner: -
--

GRANT UPDATE("qc_staff") ON TABLE "public"."treatments" TO "authenticated";


--
-- Name: FUNCTION "create_treatment"("p_customer_name" "text", "p_customer_phone" "text", "p_items" "jsonb", "p_plate_number" "text", "p_treatment_type" "text", "p_notes" "text", "p_price_mode" "text", "p_discount" numeric, "p_wash_staff" "text", "p_qc_staff" "text", "p_payment_method" "text"); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."create_treatment"("p_customer_name" "text", "p_customer_phone" "text", "p_items" "jsonb", "p_plate_number" "text", "p_treatment_type" "text", "p_notes" "text", "p_price_mode" "text", "p_discount" numeric, "p_wash_staff" "text", "p_qc_staff" "text", "p_payment_method" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_treatment"("p_customer_name" "text", "p_customer_phone" "text", "p_items" "jsonb", "p_plate_number" "text", "p_treatment_type" "text", "p_notes" "text", "p_price_mode" "text", "p_discount" numeric, "p_wash_staff" "text", "p_qc_staff" "text", "p_payment_method" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."create_treatment"("p_customer_name" "text", "p_customer_phone" "text", "p_items" "jsonb", "p_plate_number" "text", "p_treatment_type" "text", "p_notes" "text", "p_price_mode" "text", "p_discount" numeric, "p_wash_staff" "text", "p_qc_staff" "text", "p_payment_method" "text") TO "service_role";


--
-- Name: FUNCTION "delete_cash_expense"("p_id" bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."delete_cash_expense"("p_id" bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."delete_cash_expense"("p_id" bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."delete_cash_expense"("p_id" bigint) TO "service_role";


--
-- Name: FUNCTION "end_sessions_on_deactivate"(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."end_sessions_on_deactivate"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."end_sessions_on_deactivate"() TO "service_role";


--
-- Name: FUNCTION "is_active_user"(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."is_active_user"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."is_active_user"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."is_active_user"() TO "service_role";


--
-- Name: FUNCTION "is_admin"(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."is_admin"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."is_admin"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."is_admin"() TO "service_role";


--
-- Name: FUNCTION "is_cash_day_closed"("p_date" "date"); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."is_cash_day_closed"("p_date" "date") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."is_cash_day_closed"("p_date" "date") TO "service_role";


--
-- Name: FUNCTION "is_supervisor"(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."is_supervisor"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."is_supervisor"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."is_supervisor"() TO "service_role";


--
-- Name: FUNCTION "kasbon_balance"("p_profile_id" "uuid"); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."kasbon_balance"("p_profile_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."kasbon_balance"("p_profile_id" "uuid") TO "authenticated";
GRANT ALL ON FUNCTION "public"."kasbon_balance"("p_profile_id" "uuid") TO "service_role";


--
-- Name: FUNCTION "pay_wage"("p_profile_id" "uuid", "p_date" "date", "p_amount" numeric, "p_channel" "text"); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."pay_wage"("p_profile_id" "uuid", "p_date" "date", "p_amount" numeric, "p_channel" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."pay_wage"("p_profile_id" "uuid", "p_date" "date", "p_amount" numeric, "p_channel" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."pay_wage"("p_profile_id" "uuid", "p_date" "date", "p_amount" numeric, "p_channel" "text") TO "service_role";


--
-- Name: FUNCTION "protect_treatment_direct_updates"(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION "public"."protect_treatment_direct_updates"() TO "anon";
GRANT ALL ON FUNCTION "public"."protect_treatment_direct_updates"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."protect_treatment_direct_updates"() TO "service_role";


--
-- Name: TABLE "payments"; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT,INSERT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."payments" TO "authenticated";
GRANT ALL ON TABLE "public"."payments" TO "service_role";


--
-- Name: FUNCTION "record_payment"("p_treatment_id" bigint, "p_payment_method" "text"); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."record_payment"("p_treatment_id" bigint, "p_payment_method" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."record_payment"("p_treatment_id" bigint, "p_payment_method" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."record_payment"("p_treatment_id" bigint, "p_payment_method" "text") TO "service_role";


--
-- Name: FUNCTION "reopen_cash_day"("p_date" "date"); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."reopen_cash_day"("p_date" "date") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."reopen_cash_day"("p_date" "date") TO "authenticated";
GRANT ALL ON FUNCTION "public"."reopen_cash_day"("p_date" "date") TO "service_role";


--
-- Name: FUNCTION "require_promo_proof_to_close"(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."require_promo_proof_to_close"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."require_promo_proof_to_close"() TO "authenticated";
GRANT ALL ON FUNCTION "public"."require_promo_proof_to_close"() TO "service_role";


--
-- Name: FUNCTION "require_verified_payment_to_close"(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."require_verified_payment_to_close"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."require_verified_payment_to_close"() TO "service_role";


--
-- Name: FUNCTION "restore_shelf_stock"(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."restore_shelf_stock"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."restore_shelf_stock"() TO "service_role";


--
-- Name: FUNCTION "set_attendance"("p_profile_id" "uuid", "p_date" "date", "p_present" boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."set_attendance"("p_profile_id" "uuid", "p_date" "date", "p_present" boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_attendance"("p_profile_id" "uuid", "p_date" "date", "p_present" boolean) TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_attendance"("p_profile_id" "uuid", "p_date" "date", "p_present" boolean) TO "service_role";


--
-- Name: FUNCTION "set_kasbon_repay_percent"("p_percent" numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."set_kasbon_repay_percent"("p_percent" numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_kasbon_repay_percent"("p_percent" numeric) TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_kasbon_repay_percent"("p_percent" numeric) TO "service_role";


--
-- Name: FUNCTION "set_kasbon_repayment"("p_profile_id" "uuid", "p_date" "date", "p_amount" numeric, "p_override" boolean, "p_reason" "text"); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."set_kasbon_repayment"("p_profile_id" "uuid", "p_date" "date", "p_amount" numeric, "p_override" boolean, "p_reason" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_kasbon_repayment"("p_profile_id" "uuid", "p_date" "date", "p_amount" numeric, "p_override" boolean, "p_reason" "text") TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_kasbon_repayment"("p_profile_id" "uuid", "p_date" "date", "p_amount" numeric, "p_override" boolean, "p_reason" "text") TO "service_role";


--
-- Name: FUNCTION "set_meal_allowance"("p_amount" numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."set_meal_allowance"("p_amount" numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_meal_allowance"("p_amount" numeric) TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_meal_allowance"("p_amount" numeric) TO "service_role";


--
-- Name: FUNCTION "set_opening_cash"("p_date" "date", "p_amount" numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."set_opening_cash"("p_date" "date", "p_amount" numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_opening_cash"("p_date" "date", "p_amount" numeric) TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_opening_cash"("p_date" "date", "p_amount" numeric) TO "service_role";


--
-- Name: FUNCTION "set_service_prices"("p_service_id" bigint, "p_price" numeric, "p_promo_price" numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."set_service_prices"("p_service_id" bigint, "p_price" numeric, "p_promo_price" numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_service_prices"("p_service_id" bigint, "p_price" numeric, "p_promo_price" numeric) TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_service_prices"("p_service_id" bigint, "p_price" numeric, "p_promo_price" numeric) TO "service_role";


--
-- Name: FUNCTION "set_service_promo_price"("p_service_id" bigint, "p_promo_price" numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."set_service_promo_price"("p_service_id" bigint, "p_promo_price" numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_service_promo_price"("p_service_id" bigint, "p_promo_price" numeric) TO "authenticated";
GRANT ALL ON FUNCTION "public"."set_service_promo_price"("p_service_id" bigint, "p_promo_price" numeric) TO "service_role";


--
-- Name: FUNCTION "treatment_has_promo"("p_treatment_id" bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."treatment_has_promo"("p_treatment_id" bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."treatment_has_promo"("p_treatment_id" bigint) TO "authenticated";
GRANT ALL ON FUNCTION "public"."treatment_has_promo"("p_treatment_id" bigint) TO "service_role";


--
-- Name: FUNCTION "wage_adjustments_block_closed_day"(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION "public"."wage_adjustments_block_closed_day"() FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."wage_adjustments_block_closed_day"() TO "service_role";


--
-- Name: TABLE "profiles"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE "public"."profiles" TO "authenticated";
GRANT ALL ON TABLE "public"."profiles" TO "service_role";


--
-- Name: TABLE "active_staff_names"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE "public"."active_staff_names" TO "service_role";
GRANT SELECT ON TABLE "public"."active_staff_names" TO "authenticated";


--
-- Name: TABLE "attendance"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE "public"."attendance" TO "service_role";
GRANT SELECT ON TABLE "public"."attendance" TO "authenticated";


--
-- Name: SEQUENCE "attendance_id_seq"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE "public"."attendance_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."attendance_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."attendance_id_seq" TO "service_role";


--
-- Name: TABLE "cash_days"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE "public"."cash_days" TO "service_role";
GRANT SELECT ON TABLE "public"."cash_days" TO "authenticated";


--
-- Name: TABLE "cash_expenses"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE "public"."cash_expenses" TO "service_role";
GRANT SELECT ON TABLE "public"."cash_expenses" TO "authenticated";


--
-- Name: SEQUENCE "cash_expenses_id_seq"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE "public"."cash_expenses_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."cash_expenses_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."cash_expenses_id_seq" TO "service_role";


--
-- Name: TABLE "kasbon_entries"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE "public"."kasbon_entries" TO "service_role";
GRANT SELECT ON TABLE "public"."kasbon_entries" TO "authenticated";


--
-- Name: SEQUENCE "kasbon_entries_id_seq"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE "public"."kasbon_entries_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."kasbon_entries_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."kasbon_entries_id_seq" TO "service_role";


--
-- Name: SEQUENCE "payments_id_seq"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE "public"."payments_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."payments_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."payments_id_seq" TO "service_role";


--
-- Name: TABLE "photos"; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."photos" TO "authenticated";
GRANT ALL ON TABLE "public"."photos" TO "service_role";


--
-- Name: SEQUENCE "photos_id_seq"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE "public"."photos_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."photos_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."photos_id_seq" TO "service_role";


--
-- Name: TABLE "service_wage_rates"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE "public"."service_wage_rates" TO "authenticated";
GRANT ALL ON TABLE "public"."service_wage_rates" TO "service_role";


--
-- Name: TABLE "services"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE "public"."services" TO "authenticated";
GRANT ALL ON TABLE "public"."services" TO "service_role";


--
-- Name: SEQUENCE "services_id_seq"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE "public"."services_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."services_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."services_id_seq" TO "service_role";


--
-- Name: SEQUENCE "shelf_items_id_seq"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE "public"."shelf_items_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."shelf_items_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."shelf_items_id_seq" TO "service_role";


--
-- Name: TABLE "treatment_items"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE "public"."treatment_items" TO "authenticated";
GRANT ALL ON TABLE "public"."treatment_items" TO "service_role";


--
-- Name: SEQUENCE "treatment_items_id_seq"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE "public"."treatment_items_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."treatment_items_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."treatment_items_id_seq" TO "service_role";


--
-- Name: TABLE "treatment_logs"; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT,INSERT,REFERENCES,TRIGGER,TRUNCATE,MAINTAIN ON TABLE "public"."treatment_logs" TO "authenticated";
GRANT ALL ON TABLE "public"."treatment_logs" TO "service_role";


--
-- Name: SEQUENCE "treatment_logs_id_seq"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE "public"."treatment_logs_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."treatment_logs_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."treatment_logs_id_seq" TO "service_role";


--
-- Name: TABLE "treatment_summary"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE "public"."treatment_summary" TO "service_role";
GRANT SELECT ON TABLE "public"."treatment_summary" TO "authenticated";


--
-- Name: SEQUENCE "treatments_id_seq"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE "public"."treatments_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."treatments_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."treatments_id_seq" TO "service_role";


--
-- Name: TABLE "wage_adjustments"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE "public"."wage_adjustments" TO "authenticated";
GRANT ALL ON TABLE "public"."wage_adjustments" TO "service_role";


--
-- Name: SEQUENCE "wage_adjustments_id_seq"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON SEQUENCE "public"."wage_adjustments_id_seq" TO "anon";
GRANT ALL ON SEQUENCE "public"."wage_adjustments_id_seq" TO "authenticated";
GRANT ALL ON SEQUENCE "public"."wage_adjustments_id_seq" TO "service_role";


--
-- Name: TABLE "wage_settings"; Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON TABLE "public"."wage_settings" TO "service_role";
GRANT SELECT ON TABLE "public"."wage_settings" TO "authenticated";


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";


--
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: public; Owner: -
--



--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";


--
-- Name: DEFAULT PRIVILEGES FOR FUNCTIONS; Type: DEFAULT ACL; Schema: public; Owner: -
--



--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: -
--

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";


--
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: public; Owner: -
--



--
-- PostgreSQL database dump complete
--

\unrestrict ob6xG145f7lL9WUgeH781Naez9jUw4UBjg1rgeXbIKLbDlwnIcYPJominSwwblc

