#!/bin/bash
set -euo pipefail

echo "Starting database migrations..."
DB_CLUSTER_ARN="$1"
SECRET_ARN="$2"
DATABASE_NAME="$3"

cd ./migrations

echo "Ensuring 'applied_migrations' table exists..."
aws rds-data execute-statement \
  --resource-arn "$DB_CLUSTER_ARN" \
  --secret-arn "$SECRET_ARN" \
  --database "$DATABASE_NAME" \
  --sql "CREATE TABLE IF NOT EXISTS applied_migrations (
          filename VARCHAR(255) PRIMARY KEY,
          applied_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        );"

for migration_file in $(ls -v *.sql); do
  echo "Checking migration: $migration_file"

  # Check if the migration was already applied
  APPLIED=$(aws rds-data execute-statement \
    --resource-arn "$DB_CLUSTER_ARN" \
    --secret-arn "$SECRET_ARN" \
    --database "$DATABASE_NAME" \
    --sql "SELECT COUNT(*) FROM applied_migrations WHERE filename = '$migration_file';" \
    --query 'records[0][0].longValue' \
    --output text)

  if [ "$APPLIED" = "0" ]; then
    echo "Applying migration: $migration_file"

    # Start a new transaction
    TX_ID=$(aws rds-data begin-transaction \
      --resource-arn "$DB_CLUSTER_ARN" \
      --secret-arn "$SECRET_ARN" \
      --database "$DATABASE_NAME" \
      --query 'transactionId' \
      --output text)

    echo "Transaction started: $TX_ID"

    FAILED=0
    TMPFILE=$(mktemp)
    awk 'BEGIN { RS=";"; ORS=";" } { gsub(/\n/, " "); print $0 }' "$migration_file" > "$TMPFILE"

    while IFS= read -r STATEMENT; do
      STATEMENT=$(echo "$STATEMENT" | xargs)
      if [ -n "$STATEMENT" ]; then
        echo "Executing: $STATEMENT"
        if ! aws rds-data execute-statement \
          --resource-arn "$DB_CLUSTER_ARN" \
          --secret-arn "$SECRET_ARN" \
          --database "$DATABASE_NAME" \
          --transaction-id "$TX_ID" \
          --sql "$STATEMENT"; then
            echo "❌ Error in statement. Rolling back..."
            aws rds-data rollback-transaction \
              --resource-arn "$DB_CLUSTER_ARN" \
              --secret-arn "$SECRET_ARN" \
              --transaction-id "$TX_ID"
            FAILED=1
            break
        fi
      fi
    done < "$TMPFILE"
    rm -f "$TMPFILE"

    if [ "$FAILED" = "0" ]; then
      echo "📝 Recording applied migration: $migration_file"
      aws rds-data execute-statement \
        --resource-arn "$DB_CLUSTER_ARN" \
        --secret-arn "$SECRET_ARN" \
        --database "$DATABASE_NAME" \
        --transaction-id "$TX_ID" \
        --sql "INSERT INTO applied_migrations (filename) VALUES ('$migration_file');"

      aws rds-data commit-transaction \
        --resource-arn "$DB_CLUSTER_ARN" \
        --secret-arn "$SECRET_ARN" \
        --transaction-id "$TX_ID"

      echo "✅ Migration applied: $migration_file"
    fi
  else
    echo "⏭️ Skipping already applied migration: $migration_file"
  fi
done

echo "All migrations completed successfully."
