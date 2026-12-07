#!/usr/bin/env bash
# 20261209100000_event_content_guest_list.sql replaces live functions behind a compare-and-swap guard; see guard_before.sh for what is checked.
set -euo pipefail
cd "$(dirname "$0")/../.."
NAME="event page content and guest list"
MIG=supabase/migrations/20261209100000_event_content_guest_list.sql
UNCHANGED="select not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'site_events' and column_name = 'house_rules')"
FUNCS=(
  "list_org_events|p_org uuid|uuid"
  "save_org_event|p_org uuid, p_event uuid, p_details jsonb|uuid, uuid, jsonb"
)
. tests/db/guard_before.sh
