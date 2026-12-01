namespace :budget_migration do
  desc "Import the legacy budget app (accounts, categories, transactions, budgets, house plan) into a Sure family. " \
       "Set FAMILY_ID or EMAIL, BUDGET_DB_HOST/PORT/NAME/USER/PASSWORD for the source, and DRY_RUN=1 to preview."
  task import: :environment do
    family = BudgetMigration::Importer.family_from_env
    dry_run = ActiveModel::Type::Boolean.new.cast(ENV["DRY_RUN"]) || false

    puts "Importing into family #{family.id} (#{family.name.presence || "unnamed"})#{" - DRY RUN" if dry_run}"

    summary = BudgetMigration::Importer.new(source: BudgetMigration::PgSource.from_env, family: family, dry_run: dry_run).call
    puts summary
  rescue BudgetMigration::Importer::FamilyNotFound => error
    abort error.message
  end
end
