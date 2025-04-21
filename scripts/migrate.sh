#!/bin/bash
set -euo pipefail

echo "🚀 Starting database migrations..."

# Input parameters
DB_CLUSTER_ARN="$1"
SECRET_ARN="$2"
DATABASE_NAME="$3"

# Move into migrations directory
cd ./migrations

# Create migrations tracking table if needed
echo "🛠️ Ensuring 'applied_migrations' table exists..."
aws rds-data execute-statement \
  --resource-arn "$DB_CLUSTER_ARN" \
  --secret-arn "$SECRET_ARN" \
  --database "$DATABASE_NAME" \
  --sql "CREATE TABLE IF NOT EXISTS applied_migrations (
          filename VARCHAR(255) PRIMARY KEY,
          applied_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
        );"

# Loop through sorted migration files
for migration_file in $(ls -v *.sql); do
  echo "🔎 Checking migration: $migration_file"

  # Check if the migration was already applied
  APPLIED=$(aws rds-data execute-statement \
    --resource-arn "$DB_CLUSTER_ARN" \
    --secret-arn "$SECRET_ARN" \
    --database "$DATABASE_NAME" \
    --sql "SELECT COUNT(*) FROM applied_migrations WHERE filename = '$migration_file';" \
    --query 'records[0][0].longValue' \
    --output text)

  if [ "$APPLIED" = "0" ]; then
    echo "📦 Applying migration: $migration_file"

    # Start a new transaction
    TX_ID=$(aws rds-data begin-transaction \
      --resource-arn "$DB_CLUSTER_ARN" \
      --secret-arn "$SECRET_ARN" \
      --database "$DATABASE_NAME" \
      --query 'transactionId' \
      --output text)

    echo "🔗 Transaction started: $TX_ID"

    # Read entire SQL file content
    SQL_CONTENT=$(<"$migration_file")

    # Execute the entire file content inside transaction
    aws rds-data execute-statement \
      --resource-arn "$DB_CLUSTER_ARN" \
      --secret-arn "$SECRET_ARN" \
      --database "$DATABASE_NAME" \
      --transaction-id "$TX_ID" \
      --sql "$SQL_CONTENT"

    # Insert migration record inside transaction
    echo "📝 Recording applied migration: $migration_file"
    aws rds-data execute-statement \
      --resource-arn "$DB_CLUSTER_ARN" \
      --secret-arn "$SECRET_ARN" \
      --database "$DATABASE_NAME" \
      --transaction-id "$TX_ID" \
      --sql "INSERT INTO applied_migrations (filename) VALUES ('$migration_file');"

    # Commit the transaction
    aws rds-data commit-transaction \
      --resource-arn "$DB_CLUSTER_ARN" \
      --secret-arn "$SECRET_ARN" \
      --transaction-id "$TX_ID"

    echo "✅ Successfully applied and recorded: $migration_file"

  else
    echo "⏭️ Skipping already applied migration: $migration_file"
  fi
done

echo "🎉 All migrations completed successfully."
