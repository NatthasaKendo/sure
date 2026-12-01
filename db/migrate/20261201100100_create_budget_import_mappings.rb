class CreateBudgetImportMappings < ActiveRecord::Migration[8.1]
  def change
    # Remembers which Sure record a row of the legacy "budget" app became, so the
    # `budget_migration:import` rake task can be re-run without duplicating data.
    create_table :budget_import_mappings, id: :uuid do |t|
      t.references :family, null: false, foreign_key: { on_delete: :cascade }, type: :uuid
      t.string :source_kind, null: false
      t.string :source_id, null: false
      t.string :target_type, null: false
      t.uuid :target_id, null: false

      t.timestamps
    end

    add_index :budget_import_mappings, [ :family_id, :source_kind, :source_id ], unique: true,
              name: "index_budget_import_mappings_on_family_and_source"
  end
end
