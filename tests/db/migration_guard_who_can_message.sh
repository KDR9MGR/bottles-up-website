#!/usr/bin/env bash
# 20261208100000_who_can_message.sql replaces live functions behind a compare-and-swap guard; see guard_before.sh for what is checked.
set -euo pipefail
cd "$(dirname "$0")/../.."
NAME="who can message me"
MIG=supabase/migrations/20261208100000_who_can_message.sql
UNCHANGED="select not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'site_profiles' and column_name = 'message_from')"
FUNCS=(
  "dm_start_direct|p_actor uuid, p_other uuid|uuid, uuid"
  "dm_start_group|p_actor uuid, p_title text, p_members uuid[]|uuid, text, uuid[]"
  "dm_group_add|p_actor uuid, p_conversation uuid, p_member uuid|uuid, uuid, uuid"
  "dm_send|p_actor uuid, p_conversation uuid, p_body text, p_client_key text, p_ref_kind text, p_ref_id uuid|uuid, uuid, text, text, text, uuid"
)
. tests/db/guard_before.sh
