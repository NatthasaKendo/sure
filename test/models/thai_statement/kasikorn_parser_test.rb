require "test_helper"

class ThaiStatement::KasikornParserTest < ActiveSupport::TestCase
  include ThaiStatementTestHelper

  setup do
    @rows = [
      plain_row(100, [ "ยอดยกมา", 150 ], [ "10,000.00", 480 ]),
      statement_row(120, date: "05-01-26", label: "รับโอนเงิน", deposit: "2,500.00", balance: "12,500.00",
                         details: "จาก พร้อมเพย์ X1234 สมชาย ใจดี"),
      statement_row(140, date: "06-01-26", label: "ชำระด้วยบัตรเดบิต", withdraw: "150.00", balance: "12,350.00",
                         details: "เพื่อชำระ Ref 123456 แมคโดนัลด์ สาขา (บางนา)")
    ]
  end

  test "reads dates as Gregorian dd-mm-yy" do
    result = ThaiStatement::KasikornParser.parse(@rows)

    assert_equal :kasikorn, result.bank
    assert_equal [ Date.new(2026, 1, 5), Date.new(2026, 1, 6) ], result.transactions.map(&:date)
  end

  test "tells credits from debits by the column the amount sits in" do
    credit, debit = ThaiStatement::KasikornParser.parse(@rows).transactions

    assert_equal :income, credit.type
    assert_equal BigDecimal("2500.00"), credit.amount
    assert_equal :expense, debit.type
    assert_equal BigDecimal("150.00"), debit.amount
  end

  test "describes a transfer in with its counterparty" do
    credit = ThaiStatement::KasikornParser.parse(@rows).transactions.first

    assert_equal "รับโอนเงิน - สมชาย ใจดี", credit.description
  end

  test "describes a card payment with its merchant" do
    debit = ThaiStatement::KasikornParser.parse(@rows).transactions.second

    assert_equal "บัตรเดบิต (Card) - แมคโดนัลด์ สาขา", debit.description
  end

  test "keeps the whole line for reference" do
    credit = ThaiStatement::KasikornParser.parse(@rows).transactions.first

    assert_includes credit.raw_line, "05-01-26 10:15 รับโอนเงิน 2,500.00 12,500.00"
  end

  test "folds a wrapped second line back into its transaction" do
    wrapped = [
      *@rows,
      plain_row(160, [ "07-01-26", 20 ], [ "10:15", 100 ], [ "ถอนเงินสด", 150 ]),
      [
        amount_item("1,000.00", WITHDRAW_RIGHT, 170),
        amount_item("11,350.00", BALANCE_RIGHT, 170),
        text_item("รหัสอ้างอิง ABC123", 560, 170)
      ]
    ]

    withdrawal = ThaiStatement::KasikornParser.parse(wrapped).transactions.last

    assert_equal Date.new(2026, 1, 7), withdrawal.date
    assert_equal :expense, withdrawal.type
    assert_equal BigDecimal("1000.00"), withdrawal.amount
    assert_equal "ถอนเงินสด (ATM) - ABC123", withdrawal.description
  end

  test "does not fold a distant undated row into the previous transaction" do
    rows = [ *@rows, plain_row(400, [ "Page 1 of 2", 150 ], [ "9,999.00", 480 ]) ]

    assert_equal 2, ThaiStatement::KasikornParser.parse(rows).transactions.size
  end

  test "has no warnings when balances follow from the carried-forward balance" do
    assert_empty ThaiStatement::KasikornParser.parse(@rows).warnings
  end

  test "warns when a balance does not follow from the previous one" do
    rows = [
      *@rows,
      statement_row(160, date: "08-01-26", label: "รับเงิน", deposit: "100.00", balance: "99,999.00")
    ]

    warning = ThaiStatement::KasikornParser.parse(rows).warnings.sole

    assert_equal :balance_mismatch, warning.key
    assert_equal({ date: "08-01-26", balance: "99999.00", expected: "12450.00" }, warning.params)
  end

  test "skips a row with an impossible date and says so" do
    rows = [ *@rows, statement_row(160, date: "31-02-26", label: "รับเงิน", deposit: "100.00", balance: "12,450.00") ]

    result = ThaiStatement::KasikornParser.parse(rows)

    assert_equal 2, result.transactions.size
    assert_includes result.warnings.map(&:key), :invalid_date
  end

  test "reports a missing table layout" do
    result = ThaiStatement::KasikornParser.parse([ plain_row(100, [ "KASIKORNBANK", 20 ]) ])

    assert_empty result.transactions
    assert_equal [ :no_layout ], result.warnings.map(&:key)
  end

  test "reads a statement with only debits by the change in balance" do
    rows = [
      plain_row(100, [ "ยอดยกมา", 150 ], [ "1,000.00", 480 ]),
      statement_row(120, date: "05-01-26", label: "โอนเงิน", withdraw: "100.00", balance: "900.00"),
      statement_row(140, date: "06-01-26", label: "โอนเงิน", withdraw: "50.00", balance: "850.00")
    ]

    result = ThaiStatement::KasikornParser.parse(rows)

    assert_equal [ :expense, :expense ], result.transactions.map(&:type)
    assert_equal [ BigDecimal("100.00"), BigDecimal("50.00") ], result.transactions.map(&:amount)
  end

  test "reads a statement with only credits by the change in balance" do
    rows = [
      plain_row(100, [ "ยอดยกมา", 150 ], [ "1,000.00", 480 ]),
      statement_row(120, date: "05-01-26", label: "โอนเงิน", deposit: "100.00", balance: "1,100.00"),
      statement_row(140, date: "06-01-26", label: "โอนเงิน", deposit: "50.00", balance: "1,150.00")
    ]

    assert_equal [ :income, :income ], ThaiStatement::KasikornParser.parse(rows).transactions.map(&:type)
  end

  test "ignores rows without a time or without two amounts" do
    rows = [
      *@rows,
      plain_row(160, [ "08-01-26", 20 ], [ "รายการ", 150 ], [ "1.00", 350 ], [ "2.00", 480 ]),
      statement_row(180, date: "08-01-26", label: "รับเงิน", deposit: "100.00")
    ]

    assert_equal 2, ThaiStatement::KasikornParser.parse(rows).transactions.size
  end
end
