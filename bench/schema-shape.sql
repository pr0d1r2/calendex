-- Product-table shape of one database (root V12), read by
-- bench/schema-check.sh: one line per table, column, constraint and index,
-- sorted bytewise, with no OID or column position, so two databases of the
-- same shape print the same bytes. Index definitions drop the index name;
-- `index-name` lines compare names apart. psql variable `exempt` is the
-- regex of exempt (job-queue, migration-version) table names.

WITH t AS (
  SELECT c.oid, c.relname, c.relpersistence
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public' AND c.relkind IN ('r', 'p')
    AND c.relname !~ :'exempt'
)
SELECT line FROM (
  SELECT format('table %s persistence=%s', relname, relpersistence) AS line FROM t
  UNION ALL
  SELECT format('column %s.%s %s null=%s default=%s identity=%s generated=%s',
                t.relname, a.attname, format_type(a.atttypid, a.atttypmod),
                CASE WHEN a.attnotnull THEN 'NO' ELSE 'YES' END,
                coalesce(pg_get_expr(d.adbin, d.adrelid), '-'),
                coalesce(nullif(a.attidentity, ''), '-'),
                coalesce(nullif(a.attgenerated, ''), '-'))
  FROM t JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum > 0 AND NOT a.attisdropped
  LEFT JOIN pg_attrdef d ON d.adrelid = t.oid AND d.adnum = a.attnum
  UNION ALL
  SELECT format('constraint %s %s %s: %s', t.relname, k.contype, k.conname,
                pg_get_constraintdef(k.oid))
  FROM t JOIN pg_constraint k ON k.conrelid = t.oid AND k.contype IN ('c', 'x', 'p', 'u', 'f')
  UNION ALL
  SELECT format('index %s %s', t.relname,
                replace(pg_get_indexdef(i.indexrelid), quote_ident(ic.relname) || ' ON ', '<name> ON '))
  FROM t JOIN pg_index i ON i.indrelid = t.oid
  JOIN pg_class ic ON ic.oid = i.indexrelid
  UNION ALL
  SELECT format('index-name %s %s', t.relname, ic.relname)
  FROM t JOIN pg_index i ON i.indrelid = t.oid
  JOIN pg_class ic ON ic.oid = i.indexrelid
) AS facts
ORDER BY line COLLATE "C";
