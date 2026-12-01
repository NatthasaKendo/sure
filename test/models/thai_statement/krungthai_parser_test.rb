require "test_helper"

class ThaiStatement::KrungthaiParserTest < ActiveSupport::TestCase
  include ThaiStatementTestHelper

  setup do
    @rows = [
      statement_row(120, date: "25/01/69", label: "BSD02", deposit: "30,000.00", balance: "35,000.00",
                         details: "T.C.C.TECHNOLO"),
      statement_row(140, date: "26/01/69", label: "MORISW", withdraw: "500.00", balance: "34,500.00",
                         details: "โอนเงินออก-พร้อมเพย์ 123-456789"),
      statement_row(160, date: "27/01/69", label: "ชำระ", withdraw: "299.00", balance: "34,201.00",
                         details: "MSISDN 0812345678")
    ]
  end

  test "converts two-digit Buddhist years to Gregorian dates" do
    result = ThaiStatement::KrungthaiParser.parse(@rows)

    assert_equal :krungthai, result.bank
    assert_equal [ Date.new(2026, 1, 25), Date.new(2026, 1, 26), Date.new(2026, 1, 27) ], result.transactions.map(&:date)
  end

  test "tells credits from debits by the column the amount sits in" do
    salary, transfer, payment = ThaiStatement::KrungthaiParser.parse(@rows).transactions

    assert_equal [ :income, BigDecimal("30000.00") ], [ salary.type, salary.amount ]
    assert_equal [ :expense, BigDecimal("500.00") ], [ transfer.type, transfer.amount ]
    assert_equal [ :expense, BigDecimal("299.00") ], [ payment.type, payment.amount ]
  end

  test "names the employer on a salary credit" do
    salary = ThaiStatement::KrungthaiParser.parse(@rows).transactions.first

    assert_equal "เงินเดือน (Salary) - T.C.C. Technology", salary.description
  end

  test "describes a PromptPay transfer with its reference" do
    transfer = ThaiStatement::KrungthaiParser.parse(@rows).transactions.second

    assert_equal "โอนพร้อมเพย์ (PromptPay) - 123-456789", transfer.description
  end

  test "describes a payment with the mobile number" do
    payment = ThaiStatement::KrungthaiParser.parse(@rows).transactions.third

    assert_equal "ชำระเงิน (Payment) - 0812345678", payment.description
  end

  test "warns when a balance does not follow from the previous one" do
    rows = [
      *@rows,
      statement_row(180, date: "28/01/69", label: "ชำระ", withdraw: "100.00", balance: "1.00")
    ]

    warning = ThaiStatement::KrungthaiParser.parse(rows).warnings.sole

    assert_equal :balance_mismatch, warning.key
    assert_equal "28/01/69", warning.params[:date]
  end

  test "does not read Kasikorn style dates" do
    rows = [ statement_row(120, date: "25-01-26", label: "รับเงิน", deposit: "10.00", balance: "20.00") ]

    result = ThaiStatement::KrungthaiParser.parse(rows)

    assert_empty result.transactions
    assert_equal [ :no_layout ], result.warnings.map(&:key)
  end

  test "reports when a table has a layout but no transaction could be read" do
    rows = [
      statement_row(120, date: "31/02/69", label: "รับเงิน", deposit: "10.00", balance: "20.00"),
      statement_row(140, date: "31/02/69", label: "ชำระ", withdraw: "5.00", balance: "15.00")
    ]

    result = ThaiStatement::KrungthaiParser.parse(rows)

    assert_empty result.transactions
    assert_equal :no_transactions, result.warnings.first.key
    assert_includes result.warnings.map(&:key), :invalid_date
  end
end
