require "test_helper"

class ThaiStatementImportTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @account = @family.accounts.create!(name: "KBank Savings", accountable: Depository.new, balance: 0, currency: "THB")
    @import = @family.imports.create!(type: "ThaiStatementImport")
    @warning = ThaiStatement::ParseWarning.new(key: :balance_mismatch, params: { date: "06-01-25", balance: "1.00", expected: "2.00" })
    @result = ThaiStatement::Result.new(
      bank: :kasikorn,
      transactions: [
        ThaiStatement::ParsedTransaction.new(
          date: Date.new(2025, 1, 5), amount: BigDecimal("2500.00"), type: :income,
          description: "รับโอนเงิน - สมชาย ใจดี", raw_line: "05-01-25 10:15 รับโอนเงิน 2,500.00"
        ),
        ThaiStatement::ParsedTransaction.new(
          date: Date.new(2025, 1, 6), amount: BigDecimal("1150.50"), type: :expense,
          description: "บัตรเดบิต (Card) - แมคโดนัลด์", raw_line: "06-01-25 11:30 ชำระด้วยบัตรเดบิต 1,150.50"
        )
      ],
      warnings: [ @warning ]
    )
  end

  test "is a transaction import that can be created and listed" do
    assert_kind_of TransactionImport, @import
    assert_includes Import::TYPES, "ThaiStatementImport"
  end

  test "turns a parsed statement into rows for the chosen account" do
    stub_parse(@result)

    @import.import_statement!("pdf", account: @account)

    assert_equal @account, @import.account
    assert_equal 2, @import.rows_count

    income, expense = @import.rows.ordered.to_a
    assert_equal [ "2025-01-05", "2500.00", "รับโอนเงิน - สมชาย ใจดี", "THB" ], [ income.date, income.amount, income.name, income.currency ]
    assert_equal [ "2025-01-06", "-1150.50", "บัตรเดบิต (Card) - แมคโดนัลด์", "THB" ], [ expense.date, expense.amount, expense.name, expense.currency ]
  end

  test "reads inflows as inflows and outflows as outflows" do
    stub_parse(@result)

    @import.import_statement!("pdf", account: @account)

    income, expense = @import.rows.ordered.to_a
    assert_equal BigDecimal("-2500.00"), income.signed_amount
    assert_equal BigDecimal("1150.50"), expense.signed_amount
  end

  test "suggests only categories the family already has" do
    stub_parse(@result)

    @import.import_statement!("pdf", account: @account)

    income, expense = @import.rows.ordered.to_a
    assert_equal "", income.category
    assert_equal "Food & Drink", expense.category
    assert_equal [ Import::CategoryMapping ], @import.mapping_steps
    assert_equal categories(:food_and_drink), @import.mappings.categories.mappable_for("Food & Drink")
    assert_no_difference "Category.count" do
      @import.import_statement!("pdf", account: @account)
    end
  end

  test "has nothing to map when no category was suggested" do
    stub_parse(ThaiStatement::Result.new(bank: :krungthai, transactions: [ @result.transactions.first ], warnings: []))

    @import.import_statement!("pdf", account: @account)

    assert_empty @import.mapping_steps
    assert @import.reload.publishable?
  end

  test "keeps the bank and warnings for the review step" do
    stub_parse(@result)

    @import.import_statement!("pdf", account: @account)

    assert_equal "kasikorn", @import.reload.statement_bank
    assert_equal [ @warning.message ], @import.statement_warnings
  end

  test "reading a statement again replaces the earlier rows" do
    stub_parse(@result)

    2.times { @import.import_statement!("pdf", account: @account) }

    assert_equal 2, @import.reload.rows.count
    assert_equal 2, @import.rows_count
  end

  test "publishing creates the transactions in the account" do
    stub_parse(@result)
    @import.import_statement!("pdf", account: @account)

    assert_difference -> { @account.entries.count }, 2 do
      @import.import!
    end

    income = @account.entries.find_by!(name: "รับโอนเงิน - สมชาย ใจดี")
    expense = @account.entries.find_by!(name: "บัตรเดบิต (Card) - แมคโดนัลด์")
    assert_equal [ Date.new(2025, 1, 5), BigDecimal("-2500.00"), "THB" ], [ income.date, income.amount, income.currency ]
    assert_equal [ Date.new(2025, 1, 6), BigDecimal("1150.50"), "THB" ], [ expense.date, expense.amount, expense.currency ]
    assert_equal categories(:food_and_drink), expense.entryable.category
    assert_nil income.entryable.category
  end

  test "does not import a transaction the account already has" do
    stub_parse(@result)
    @import.import_statement!("pdf", account: @account)
    @import.import!

    again = @family.imports.create!(type: "ThaiStatementImport")
    again.import_statement!("pdf", account: @account)

    assert_no_difference -> { @account.entries.count } do
      again.import!
    end
  end

  test "refuses an account that is not in baht" do
    stub_parse(@result)
    usd_account = accounts(:depository)

    assert_raises(ThaiStatement::CurrencyMismatchError) do
      @import.import_statement!("pdf", account: usd_account)
    end

    assert_equal 0, @import.reload.rows_count
    assert_nil @import.account
  end

  test "refuses a statement from an unsupported bank" do
    stub_parse(ThaiStatement::Result.new(bank: :unknown, transactions: [], warnings: []))

    assert_raises(ThaiStatement::UnsupportedBankError) do
      @import.import_statement!("pdf", account: @account)
    end
  end

  test "refuses a statement with no transactions" do
    stub_parse(ThaiStatement::Result.new(bank: :kasikorn, transactions: [], warnings: []))

    assert_raises(ThaiStatement::NoTransactionsError) do
      @import.import_statement!("pdf", account: @account)
    end

    assert_equal 0, @import.reload.rows_count
  end

  test "lets a PDF that cannot be read raise" do
    assert_raises(ThaiStatement::UnreadablePdfError) do
      @import.import_statement!("not a pdf", account: @account)
    end
  end

  private
    def stub_parse(result)
      ThaiStatement.stubs(:parse).returns(result)
    end
end
