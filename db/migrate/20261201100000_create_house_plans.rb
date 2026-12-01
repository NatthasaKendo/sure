class CreateHousePlans < ActiveRecord::Migration[8.1]
  def change
    # Months are stored as the first day of the month (a date), never as text.
    create_table :house_plans, id: :uuid do |t|
      t.references :family, null: false, foreign_key: { on_delete: :cascade }, type: :uuid, index: { unique: true }
      t.string :currency, null: false
      t.date :start_month, null: false
      t.decimal :starting_cash, precision: 19, scale: 4, null: false, default: 0
      t.decimal :gross_income, precision: 19, scale: 4, null: false, default: 0
      t.decimal :net_income, precision: 19, scale: 4, null: false, default: 0
      t.decimal :comfort_pct, precision: 7, scale: 2, null: false, default: 30
      t.decimal :bank_dsr_min_pct, precision: 7, scale: 2, null: false, default: 40
      t.decimal :bank_dsr_max_pct, precision: 7, scale: 2, null: false, default: 50
      t.integer :emergency_months, null: false, default: 3
      t.decimal :living_expense, precision: 19, scale: 4, null: false, default: 0
      t.date :gov_measure_end
      t.integer :horizon_months, null: false, default: 72

      t.timestamps
    end

    add_check_constraint :house_plans, "horizon_months > 0", name: "chk_house_plans_horizon_positive"

    create_table :house_plan_accounts, id: :uuid do |t|
      t.references :house_plan, null: false, foreign_key: { on_delete: :cascade }, type: :uuid
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, type: :uuid

      t.timestamps
    end

    add_index :house_plan_accounts, [ :house_plan_id, :account_id ], unique: true

    create_table :house_plan_items, id: :uuid do |t|
      t.references :house_plan, null: false, foreign_key: { on_delete: :cascade }, type: :uuid
      t.string :name, null: false
      t.string :kind, null: false
      t.decimal :amount, precision: 19, scale: 4, null: false
      t.date :start_month, null: false
      t.date :end_month
      t.text :notes

      t.timestamps
    end

    add_check_constraint :house_plan_items, "kind IN ('income','expense','lump_sum')", name: "chk_house_plan_items_kind"

    # Categories whose real transactions are compared against a plan item.
    create_table :house_plan_item_categories, id: :uuid do |t|
      t.references :house_plan_item, null: false, foreign_key: { on_delete: :cascade }, type: :uuid
      t.references :category, null: false, foreign_key: { on_delete: :cascade }, type: :uuid

      t.timestamps
    end

    add_index :house_plan_item_categories, [ :house_plan_item_id, :category_id ], unique: true,
              name: "index_house_plan_item_categories_unique"

    create_table :house_plan_scenarios, id: :uuid do |t|
      t.references :house_plan, null: false, foreign_key: { on_delete: :cascade }, type: :uuid
      t.string :name, null: false
      t.date :purchase_month, null: false
      t.decimal :house_price, precision: 19, scale: 4, null: false
      t.decimal :down_payment, precision: 19, scale: 4, null: false, default: 0
      t.decimal :other_costs, precision: 19, scale: 4, null: false, default: 0
      t.decimal :annual_rate, precision: 7, scale: 4, null: false, default: 6
      t.integer :years, null: false, default: 30
      t.decimal :extra_monthly, precision: 19, scale: 4, null: false, default: 0

      t.timestamps
    end

    # Hand-entered month-end cash balances, which override the ones read from
    # the linked accounts' daily balances.
    create_table :house_plan_actuals, id: :uuid do |t|
      t.references :house_plan, null: false, foreign_key: { on_delete: :cascade }, type: :uuid
      t.date :month, null: false
      t.decimal :balance, precision: 19, scale: 4, null: false
      t.text :notes

      t.timestamps
    end

    add_index :house_plan_actuals, [ :house_plan_id, :month ], unique: true

    create_table :house_plan_tasks, id: :uuid do |t|
      t.references :house_plan, null: false, foreign_key: { on_delete: :cascade }, type: :uuid
      t.string :title, null: false
      t.boolean :done, null: false, default: false

      t.timestamps
    end
  end
end
