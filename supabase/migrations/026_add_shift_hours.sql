-- Per-person shift hours (whole hours, 0-23). Display only: wages and the
-- business-day boundary still use BUSINESS_DAY_*_HOUR in src/lib/dateRange.js.
-- The end hour is on the following calendar day when it is <= the start hour.
alter table profiles
  add column shift_start smallint not null default 7 check (shift_start between 0 and 23),
  add column shift_end   smallint not null default 4 check (shift_end between 0 and 23);
