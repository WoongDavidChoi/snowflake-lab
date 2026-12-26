#!/bin/bash
# Usage: bash cleanup.sh
# Deletes only the objects created in this lab (names start with HS_).
# Built-in objects and the connection settings are not changed.
snow sql -i <<'SQL'
DROP DATABASE IF EXISTS HS_DB;            -- all lab schemas and tables
DROP WAREHOUSE IF EXISTS HS_WH;
DROP RESOURCE MONITOR IF EXISTS HS_RM;
DROP ROLE IF EXISTS HS_ANALYST;
SQL
