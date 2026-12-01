require "test_helper"

class ThaiStatementTest < ActiveSupport::TestCase
  include ThaiStatementTestHelper

  test "detects Kasikorn from its name in Thai or English" do
    assert_equal :kasikorn, ThaiStatement.detect_bank("ธนาคารกสิกรไทย จำกัด (มหาชน)")
    assert_equal :kasikorn, ThaiStatement.detect_bank("KASIKORNBANK Statement")
    assert_equal :kasikorn, ThaiStatement.detect_bank("Account opened with K PLUS")
  end

  test "detects Krungthai from its name in Thai or English" do
    assert_equal :krungthai, ThaiStatement.detect_bank("ธนาคารกรุงไทย จำกัด (มหาชน)")
    assert_equal :krungthai, ThaiStatement.detect_bank("Krungthai Bank statement")
  end

  test "prefers the bank named first when a statement mentions both" do
    assert_equal :kasikorn, ThaiStatement.detect_bank("KASIKORNBANK\n05-01-26 โอนเงิน ไป กรุงไทย")
    assert_equal :krungthai, ThaiStatement.detect_bank("Krungthai Bank\n25/01/69 โอนเงิน ไป KASIKORN")
  end

  test "does not recognize other banks" do
    assert_equal :unknown, ThaiStatement.detect_bank("Siam Commercial Bank statement")
  end

  test "parses rows with the parser for the detected bank" do
    rows = [
      plain_row(60, [ "KASIKORNBANK", 20 ]),
      statement_row(120, date: "05-01-26", label: "รับเงิน", deposit: "100.00", balance: "1,100.00"),
      statement_row(140, date: "06-01-26", label: "ชำระเงิน", withdraw: "40.00", balance: "1,060.00")
    ]

    result = ThaiStatement.parse_rows(rows)

    assert_equal :kasikorn, result.bank
    assert_equal 2, result.transactions.size
  end

  test "hands back a warning for an unrecognized statement" do
    result = ThaiStatement.parse_rows([ plain_row(60, [ "Some other bank", 20 ]) ])

    assert_equal :unknown, result.bank
    assert_empty result.transactions
    assert_equal [ :unsupported_bank ], result.warnings.map(&:key)
  end

  test "translates warnings when they are shown" do
    warning = ThaiStatement::ParseWarning.new(key: :no_layout, params: { bank: "Kasikorn" })

    assert_equal "Could not detect the column layout of this Kasikorn statement.", warning.message
  end

  test "errors name the translation that explains them" do
    assert_equal "encrypted_pdf", ThaiStatement::EncryptedPdfError.new.i18n_key
    assert_equal "no_transactions", ThaiStatement::NoTransactionsError.new.i18n_key
  end
end
