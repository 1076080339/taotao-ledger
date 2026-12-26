-- 桃桃账本 Supabase/PostgreSQL 数据结构
-- 在 Supabase Dashboard > SQL Editor 中一次性运行。

create extension if not exists pgcrypto;

create table if not exists public.import_batches (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  file_name text not null,
  row_count integer default 0,
  imported_count integer default 0,
  status text not null default 'processing',
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

create table if not exists public.transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  date date not null,
  time time not null default '00:00',
  type text not null check (type in ('支出','收入','转账')),
  category text not null default '其他',
  account text,
  amount_cents bigint not null check (amount_cents >= 0),
  note text,
  counterparty text,
  source text not null default '手动记账',
  source_file text,
  source_row integer,
  external_id text,
  fingerprint text,
  import_batch_id uuid references public.import_batches(id) on delete set null,
  raw_json jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique(user_id, fingerprint)
);

create index if not exists transactions_user_date_idx on public.transactions(user_id, date desc);
create index if not exists transactions_user_category_idx on public.transactions(user_id, category);
create index if not exists transactions_active_idx on public.transactions(user_id, date desc) where deleted_at is null;

create table if not exists public.budget_limits (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  category text not null,
  label text not null,
  monthly_limit_cents bigint not null check (monthly_limit_cents >= 0),
  match_tag text,
  counts_as_fixed boolean not null default true,
  active boolean not null default true,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.user_settings (
  user_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  display_name text,
  currency text not null default 'CNY',
  timezone text not null default 'Asia/Shanghai',
  monthly_export_reminder boolean not null default true,
  updated_at timestamptz not null default now()
);

create table if not exists public.audit_log (
  id bigint generated always as identity primary key,
  user_id uuid not null,
  table_name text not null,
  record_id uuid not null,
  operation text not null,
  old_data jsonb,
  new_data jsonb,
  changed_at timestamptz not null default now()
);

create or replace function public.set_updated_at() returns trigger language plpgsql security invoker as $$
begin new.updated_at = now(); return new; end $$;

create or replace function public.write_audit_log() returns trigger language plpgsql security definer set search_path=public as $$
begin
  insert into public.audit_log(user_id, table_name, record_id, operation, old_data, new_data)
  values (coalesce(new.user_id,old.user_id), tg_table_name, coalesce(new.id,old.id), tg_op,
          case when tg_op in ('UPDATE','DELETE') then to_jsonb(old) end,
          case when tg_op in ('INSERT','UPDATE') then to_jsonb(new) end);
  return coalesce(new,old);
end $$;

drop trigger if exists transactions_updated_at on public.transactions;
create trigger transactions_updated_at before update on public.transactions for each row execute function public.set_updated_at();
drop trigger if exists budgets_updated_at on public.budget_limits;
create trigger budgets_updated_at before update on public.budget_limits for each row execute function public.set_updated_at();
drop trigger if exists transactions_audit on public.transactions;
create trigger transactions_audit after insert or update or delete on public.transactions for each row execute function public.write_audit_log();
drop trigger if exists budgets_audit on public.budget_limits;
create trigger budgets_audit after insert or update or delete on public.budget_limits for each row execute function public.write_audit_log();

alter table public.transactions enable row level security;
alter table public.budget_limits enable row level security;
alter table public.import_batches enable row level security;
alter table public.user_settings enable row level security;
alter table public.audit_log enable row level security;

-- 每张表只能访问自己的行；transactions 不开放客户端硬删除。
drop policy if exists "transactions_select_own" on public.transactions;
create policy "transactions_select_own" on public.transactions for select using (user_id=auth.uid());
drop policy if exists "transactions_insert_own" on public.transactions;
create policy "transactions_insert_own" on public.transactions for insert with check (user_id=auth.uid());
drop policy if exists "transactions_update_own" on public.transactions;
create policy "transactions_update_own" on public.transactions for update using (user_id=auth.uid()) with check (user_id=auth.uid());

drop policy if exists "budgets_select_own" on public.budget_limits;
create policy "budgets_select_own" on public.budget_limits for select using (user_id=auth.uid());
drop policy if exists "budgets_insert_own" on public.budget_limits;
create policy "budgets_insert_own" on public.budget_limits for insert with check (user_id=auth.uid());
drop policy if exists "budgets_update_own" on public.budget_limits;
create policy "budgets_update_own" on public.budget_limits for update using (user_id=auth.uid()) with check (user_id=auth.uid());

drop policy if exists "imports_select_own" on public.import_batches;
create policy "imports_select_own" on public.import_batches for select using (user_id=auth.uid());
drop policy if exists "imports_insert_own" on public.import_batches;
create policy "imports_insert_own" on public.import_batches for insert with check (user_id=auth.uid());
drop policy if exists "imports_update_own" on public.import_batches;
create policy "imports_update_own" on public.import_batches for update using (user_id=auth.uid()) with check (user_id=auth.uid());

drop policy if exists "settings_select_own" on public.user_settings;
create policy "settings_select_own" on public.user_settings for select using (user_id=auth.uid());
drop policy if exists "settings_insert_own" on public.user_settings;
create policy "settings_insert_own" on public.user_settings for insert with check (user_id=auth.uid());
drop policy if exists "settings_update_own" on public.user_settings;
create policy "settings_update_own" on public.user_settings for update using (user_id=auth.uid()) with check (user_id=auth.uid());

drop policy if exists "audit_select_own" on public.audit_log;
create policy "audit_select_own" on public.audit_log for select using (user_id=auth.uid());

-- 禁止匿名角色直接使用表；已登录用户仍受上面的 RLS 限制。
revoke all on public.transactions, public.budget_limits, public.import_batches, public.user_settings, public.audit_log from anon;
grant select,insert,update on public.transactions, public.budget_limits, public.import_batches, public.user_settings to authenticated;
grant select on public.audit_log to authenticated;
grant usage,select on sequence public.audit_log_id_seq to authenticated;

