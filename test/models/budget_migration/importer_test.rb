require "test_helper"

class BudgetMigration::ImporterTest < ActiveSupport::TestCase
  # Answers the same questions as BudgetMigration::PgSource from plain data.
  class StubSource
    attr_reader :accounts, :categories, :transactions, :budgets, :plan_settings, :plan_items, :plan_scenarios, :plan_actuals, :plan_checklist

    def initialize(**data)
      @accounts = data.fetch(:accounts, [])
      @categories = data.fetch(:categories, [])
      @transactions = data.fetch(:transactions, [])
      @budgets = data.fetch(:budgets, [])
      @plan_settings = data.fetch(:plan_settings, {})
      @plan_items = data.fetch(:plan_items, [])
      @plan_scenarios = data.fetch(:plan_scenarios, [])
      @plan_actuals = data.fetch(:plan_actuals, [])
      @plan_checklist = data.fetch(:plan_checklist, [])
    end
  end

  setup do
    @family = families(:empty)
    @month_ago = 30.days.ago.to_date
    @this_month = Date.current.strftime("%Y-%m")
    @source = StubSource.new(
      accounts: [
        { "id" => 1, "name" => "Main", "type" => "checking", "balance" => 5000.0, "color" => "#6366f1" },
        { "id" => 2, "name" => "Visa", "type" => "credit", "balance" => -1500.0, "color" => "#6366f1" },
        { "id" => 3, "name" => "House fund", "type" => "savings", "balance" => 1000.0, "color" => "#6366f1" }
      ],
      categories: [
        { "id" => 10, "name" => "Salary", "type" => "income", "icon" => "💼", "color" => "#22c55e" },
        { "id" => 11, "name" => "Food Budget Import", "type" => "expense", "icon" => "🍔", "color" => "#ef4444" },
        { "id" => 12, "name" => "Mystery", "type" => "expense", "icon" => "🦄", "color" => "not a color" }
      ],
      transactions: [
        { "id" => 100, "account_id" => 1, "category_id" => 10, "amount" => 10_000.0, "type" => "income", "description" => "Pay", "date" => (@month_ago - 20).iso8601, "notes" => nil },
        { "id" => 101, "account_id" => 1, "category_id" => 11, "amount" => 2_000.0, "type" => "expense", "description" => "Groceries", "date" => (@month_ago - 10).iso8601, "notes" => "weekly" },
        { "id" => 102, "account_id" => 1, "category_id" => nil, "amount" => 500.0, "type" => "expense", "description" => "", "date" => @month_ago.iso8601, "notes" => nil },
        { "id" => 103, "account_id" => 1, "category_id" => nil, "amount" => 300.0, "type" => "transfer", "description" => "Move", "date" => @month_ago.iso8601, "notes" => nil },
        { "id" => 104, "account_id" => 2, "category_id" => 11, "amount" => 1_500.0, "type" => "expense", "description" => "Dinner", "date" => @month_ago.iso8601, "notes" => nil },
        { "id" => 105, "account_id" => 99, "category_id" => nil, "amount" => 1.0, "type" => "expense", "description" => "Orphan", "date" => @month_ago.iso8601, "notes" => nil }
      ],
      budgets: [
        { "id" => 1, "category_id" => 11, "month" => @this_month, "limit_amount" => 3_000.0 },
        { "id" => 2, "category_id" => 11, "month" => "1999-01", "limit_amount" => 10.0 }
      ],
      plan_settings: { "start_month" => "2026-10", "gross_income" => 50_000, "net_income" => 46_000, "horizon_months" => 60, "savings_account_ids" => [ 3, 2 ] },
      plan_items: [
        { "id" => 1, "name" => "Salary", "kind" => "income", "amount" => 43_000.0, "start_month" => "2026-10", "end_month" => nil, "notes" => "Net", "category_ids" => [ 10, 777 ] },
        { "id" => 2, "name" => "Bonus", "kind" => "lump_sum", "amount" => 240_000.0, "start_month" => "2028-02", "end_month" => nil, "notes" => nil, "category_ids" => [] }
      ],
      plan_scenarios: [
        { "id" => 1, "name" => "A", "purchase_month" => "2028-02", "house_price" => 2_300_000.0, "down_payment" => 115_000.0, "other_costs" => 150_000.0, "annual_rate" => 6.0, "years" => 30, "extra_monthly" => 3_500.0 }
      ],
      plan_actuals: [ { "month" => "2026-10", "balance" => 12_345.0, "notes" => "checked" } ],
      plan_checklist: [ { "id" => 1, "text" => "Open account", "done" => true }, { "id" => 2, "text" => "Compare rates", "done" => false } ]
    )
  end

  def import(dry_run: false, source: @source)
    BudgetMigration::Importer.new(source: source, family: @family, dry_run: dry_run).call
  end

  def imported_account(name)
    @family.accounts.find_by!(name: name)
  end

  def final_balance(account)
    Balance::Materializer.new(account, strategy: :forward).materialize_balances
    account.balances.chronological.last.end_balance
  end

  test "maps account types to accountables in THB" do
    Account.any_instance.stubs(:sync_later)

    import

    assert_equal "Depository", imported_account("Main").accountable_type
    assert_equal "checking", imported_account("Main").subtype
    assert_equal "savings", imported_account("House fund").subtype
    assert_equal "CreditCard", imported_account("Visa").accountable_type
    assert_equal [ "THB" ], %w[Main Visa].map { |name| imported_account(name).currency }.uniq
  end

  test "an unknown account type is imported as other with a warning" do
    Account.any_instance.stubs(:sync_later)
    source = StubSource.new(accounts: [ { "id" => 1, "name" => "Mystery box", "type" => "pension", "balance" => 10.0 } ])

    summary = import(source: source)

    assert_equal "OtherAsset", imported_account("Mystery box").accountable_type
    assert_match(/unknown type/, summary.warnings.first)
  end

  test "expenses are positive entries and income negative" do
    Account.any_instance.stubs(:sync_later)

    import

    entries = imported_account("Main").entries.where(source: BudgetMigration::Importer::SOURCE).index_by(&:external_id)
    assert_equal(-10_000, entries["tx-100"].amount)
    assert_equal 2_000, entries["tx-101"].amount
    assert_equal "weekly", entries["tx-101"].notes
    assert_equal "THB", entries["tx-101"].currency
    assert_equal "(no description)", entries["tx-102"].name
    assert_equal categories_named("Food Budget Import"), entries["tx-101"].entryable.category
    assert_nil entries["tx-102"].entryable.category
  end

  test "accounts end on the balance the budget app showed" do
    Account.any_instance.stubs(:sync_later)

    import

    assert_equal 5_000, final_balance(imported_account("Main"))
    assert_equal 1_500, final_balance(imported_account("Visa"))
    assert_equal 1_000, final_balance(imported_account("House fund"))
  end

  test "transfers and transactions of unknown accounts are skipped" do
    Account.any_instance.stubs(:sync_later)

    summary = import

    assert_equal 4, summary.counts[:transactions][:created]
    assert_equal 1, summary.counts[:transactions][:skipped_transfer]
    assert_equal 1, summary.counts[:transactions][:skipped]
    assert_equal 0, @family.entries.where(external_id: "tx-103").count
  end

  test "categories get their colors and Lucide icons, with a fallback for unknown emoji" do
    Account.any_instance.stubs(:sync_later)

    import

    assert_equal "briefcase", categories_named("Salary").lucide_icon
    assert_equal "#22c55e", categories_named("Salary").color
    assert_equal "utensils", categories_named("Food Budget Import").lucide_icon
    assert_equal Category.suggested_icon("Mystery"), categories_named("Mystery").lucide_icon
    assert_match(/\A#\h{6}\z/, categories_named("Mystery").color)
  end

  test "a category that already exists by name is reused" do
    Account.any_instance.stubs(:sync_later)
    existing = @family.categories.create!(name: "Salary")

    summary = import

    assert_equal 1, summary.counts[:categories][:matched]
    assert_equal existing, @family.entries.find_by!(external_id: "tx-100").entryable.category
  end

  test "monthly limits fill the budget categories and out-of-range months are skipped" do
    Account.any_instance.stubs(:sync_later)

    summary = import

    budget = @family.budgets.find_by!(start_date: Date.current.beginning_of_month)
    assert_equal 3_000, budget.budget_categories.find_by!(category: categories_named("Food Budget Import")).budgeted_spending
    assert_equal 3_000, budget.budgeted_spending
    assert_equal 1, summary.counts[:budgets][:created]
    assert_equal 1, summary.counts[:budgets][:skipped]
  end

  test "a limit the user already set is not overwritten" do
    Account.any_instance.stubs(:sync_later)
    import
    budget = @family.budgets.find_by!(start_date: Date.current.beginning_of_month)
    budget.budget_categories.find_by!(category: categories_named("Food Budget Import")).update!(budgeted_spending: 4_000)

    summary = import

    assert_equal 4_000, budget.budget_categories.find_by!(category: categories_named("Food Budget Import")).reload.budgeted_spending
    assert_equal 1, summary.counts[:budgets][:existing]
  end

  test "imports the house plan with mapped categories and accounts" do
    Account.any_instance.stubs(:sync_later)

    import

    plan = @family.house_plan
    assert_equal "THB", plan.currency
    assert_equal Date.new(2026, 10, 1), plan.start_month
    assert_equal 50_000, plan.gross_income
    assert_equal 60, plan.horizon_months
    assert_equal 30, plan.comfort_pct
    assert_equal [ imported_account("House fund").id ], plan.savings_account_ids

    salary = plan.items.find_by!(name: "Salary")
    assert_equal [ categories_named("Salary").id ], salary.category_ids
    assert_equal "lump_sum", plan.items.find_by!(name: "Bonus").kind
    assert_equal 2_300_000, plan.scenarios.find_by!(name: "A").house_price
    assert_equal 12_345, plan.actuals.find_by!(month: "2026-10").balance
    assert_equal [ true, false ], plan.tasks.order(:created_at).map(&:done)
  end

  test "running again adds nothing" do
    Account.any_instance.stubs(:sync_later)
    import

    assert_no_difference %w[Account.count Entry.count Category.count Budget.count BudgetCategory.count BudgetImportMapping.count
                            HousePlanItem.count HousePlanScenario.count HousePlanActual.count HousePlanTask.count] do
      summary = import

      assert summary.counts.values.flat_map(&:keys).all? { |outcome| %i[existing skipped skipped_transfer].include?(outcome) }, summary.to_s
    end
  end

  test "running again picks up new transactions and keeps the balance right" do
    Account.any_instance.stubs(:sync_later)
    import

    later = StubSource.new(
      accounts: [ @source.accounts.first.merge("balance" => 4_000.0), *@source.accounts.drop(1) ],
      categories: @source.categories,
      transactions: @source.transactions + [
        { "id" => 106, "account_id" => 1, "category_id" => 11, "amount" => 1_000.0, "type" => "expense", "description" => "More", "date" => (@month_ago + 1).iso8601, "notes" => nil }
      ]
    )

    summary = import(source: later)

    assert_equal 1, summary.counts[:transactions][:created]
    assert_equal 4_000, final_balance(imported_account("Main"))
    assert_equal 4, imported_account("Main").entries.where(source: BudgetMigration::Importer::SOURCE).count
  end

  test "dry run reports what would happen and saves nothing" do
    Account.any_instance.expects(:sync_later).never

    assert_no_difference %w[Account.count Entry.count Category.count Budget.count BudgetImportMapping.count HousePlan.count HousePlanItem.count] do
      summary = import(dry_run: true)

      assert summary.dry_run
      assert_equal 3, summary.counts[:accounts][:created]
      assert_equal 4, summary.counts[:transactions][:created]
      assert_match(/DRY RUN/, summary.to_s)
    end
  end

  test "syncs the imported accounts at the end" do
    Account.any_instance.expects(:sync_later).times(3)

    import
  end

  test "plan settings missing from the source stay neutral and are reported" do
    Account.any_instance.stubs(:sync_later)

    summary = import(source: StubSource.new(plan_settings: { "gross_income" => 50_000 }))

    plan = @family.house_plan
    assert_equal 50_000, plan.gross_income
    assert_equal 0, plan.net_income
    assert_equal 0, plan.living_expense
    assert_nil plan.gov_measure_end
    assert_equal Date.current.beginning_of_month, plan.start_month
    assert_includes summary.warnings, "House plan setting net_income is missing in the source, left at the Sure default"
    assert_not_includes summary.warnings, "House plan setting gross_income is missing in the source, left at the Sure default"
  end

  test "limits are skipped with the real reason when the household budget is off" do
    Account.any_instance.stubs(:sync_later)
    @family.update!(personal_budgets: true, household_budget_enabled: false)

    summary = import

    assert summary.warnings.any? { |warning| warning.include?("turned its household budget off") }, summary.warnings.inspect
    assert_equal 0, summary.counts[:budgets][:created]
  end
  test "the summary lists every section" do
    Account.any_instance.stubs(:sync_later)

    report = import.to_s

    BudgetMigration::Importer::SECTIONS.each do |section|
      assert_includes report, section.to_s.tr("_", " ")
    end
    assert_match(/3 created/, report)
  end

  test "family comes from FAMILY_ID or the user's email" do
    assert_equal @family, BudgetMigration::Importer.family_from_env("FAMILY_ID" => @family.id)
    assert_equal users(:empty).family, BudgetMigration::Importer.family_from_env("EMAIL" => " #{users(:empty).email.upcase} ")
    assert_raises(BudgetMigration::Importer::FamilyNotFound) { BudgetMigration::Importer.family_from_env({}) }
    assert_raises(BudgetMigration::Importer::FamilyNotFound) { BudgetMigration::Importer.family_from_env("EMAIL" => "nobody@example.com") }
  end

  private
    def categories_named(name)
      @family.categories.find_by!(name: name)
    end
end
