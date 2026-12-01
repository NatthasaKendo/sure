# Which Sure record a row of the legacy "budget" app became. See
# BudgetMigration::Importer.
class BudgetImportMapping < ApplicationRecord
  belongs_to :family

  validates :source_kind, :source_id, :target_type, :target_id, presence: true
  validates :source_id, uniqueness: { scope: %i[family_id source_kind] }
end
