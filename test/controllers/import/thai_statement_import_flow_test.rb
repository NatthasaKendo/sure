require "test_helper"

class Import::ThaiStatementImportFlowTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    sign_in @user = users(:family_admin)
    @family = @user.family
    @account = @family.accounts.create!(name: "KBank Savings", accountable: Depository.new, balance: 0, currency: "THB", owner: @user)
    @import = @family.imports.create!(type: "ThaiStatementImport")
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
      warnings: [ ThaiStatement::ParseWarning.new(key: :balance_mismatch, params: { date: "06-01-25", balance: "1.00", expected: "2.00" }) ]
    )
  end

  test "the new import dialog offers the Thai statement import" do
    get new_import_url

    assert_response :success
    assert_match "Thai bank statement (PDF)", response.body
  end

  test "starting the import goes to the upload step" do
    assert_difference -> { @family.imports.where(type: "ThaiStatementImport").count }, 1 do
      post imports_url, params: { import: { type: "ThaiStatementImport" } }
    end

    assert_redirected_to import_upload_url(@family.imports.where(type: "ThaiStatementImport").order(:created_at).last)
  end

  test "upload asks for a THB account and a PDF" do
    get import_upload_url(@import)

    assert_response :success
    assert_select "select[name='import[account_id]'] option", text: "KBank Savings"
    assert_select "select[name='import[account_id]'] option", text: accounts(:depository).name, count: 0
    assert_select "input[type=file][name='import[import_file]'][accept*='pdf']"
  end

  test "upload explains when there is no THB account" do
    @account.update_columns(currency: "USD")

    get import_upload_url(@import)

    assert_response :success
    assert_select "input[type=file]", count: 0
    assert_match "Add a THB account first", response.body
  end

  test "uploading a statement goes to review with the transactions" do
    upload_statement

    assert_redirected_to import_clean_url(@import)
    assert_equal I18n.t("thai_statement_import.uploaded", count: 2), flash[:notice]
    assert_equal @account, @import.reload.account

    get import_clean_url(@import)

    assert_response :success
    assert_match "แมคโดนัลด์", response.body
    assert_match "Kasikorn (KBank)", response.body
    assert_match "does not match the running balance", response.body
  end

  test "the configuration step has nothing to configure" do
    get import_configuration_url(@import)
    assert_redirected_to import_upload_url(@import)

    upload_statement
    get import_configuration_url(@import)
    assert_redirected_to import_clean_url(@import)
  end

  test "review sends an import without rows back to the upload" do
    get import_clean_url(@import)

    assert_redirected_to import_upload_url(@import)
  end

  test "an uploaded statement can be published" do
    upload_statement

    assert_enqueued_with job: ImportJob do
      post publish_import_url(@import)
    end

    assert_redirected_to import_url(@import)
    assert_equal "importing", @import.reload.status
  end

  test "uploading without choosing an account is rejected" do
    upload_statement(account_id: "")

    assert_response :unprocessable_entity
    assert_match I18n.t("thai_statement_import.errors.account_required"), response.body
    assert_not @import.reload.uploaded?
  end

  test "uploading into an account from another family is rejected" do
    other = families(:empty).accounts.create!(name: "Not yours", accountable: Depository.new, balance: 0, currency: "THB")

    upload_statement(account_id: other.id)

    assert_response :unprocessable_entity
    assert_match I18n.t("thai_statement_import.errors.account_required"), response.body
  end

  test "uploading without a file is rejected" do
    patch import_upload_url(@import), params: { import: { account_id: @account.id } }

    assert_response :unprocessable_entity
    assert_match I18n.t("thai_statement_import.errors.file_required"), response.body
  end

  test "uploading into a non-THB account is rejected" do
    upload_statement(account_id: accounts(:depository).id)

    assert_response :unprocessable_entity
    assert_match I18n.t("thai_statement_import.errors.currency_mismatch"), response.body
    assert_not @import.reload.uploaded?
  end

  test "uploading a statement from an unsupported bank is rejected" do
    upload_statement(result: ThaiStatement::Result.new(bank: :unknown, transactions: [], warnings: []))

    assert_response :unprocessable_entity
    assert_match I18n.t("thai_statement_import.errors.unsupported_bank"), response.body
  end

  test "uploading a password-protected PDF is rejected" do
    ThaiStatement.stubs(:parse).raises(ThaiStatement::EncryptedPdfError)

    patch import_upload_url(@import), params: { import: { account_id: @account.id, import_file: statement_file } }

    assert_response :unprocessable_entity
    assert_match I18n.t("thai_statement_import.errors.encrypted_pdf"), response.body
  end

  test "an unexpected parser failure is reported as an unreadable PDF" do
    ThaiStatement.stubs(:parse).raises(RuntimeError, "boom")

    patch import_upload_url(@import), params: { import: { account_id: @account.id, import_file: statement_file } }

    assert_response :unprocessable_entity
    assert_match I18n.t("thai_statement_import.errors.unreadable_pdf"), response.body
  end

  test "uploading a file that is not a PDF is rejected" do
    patch import_upload_url(@import), params: { import: { account_id: @account.id, import_file: file_fixture_upload("imports/valid.csv", "text/csv") } }

    assert_response :unprocessable_entity
    assert_match I18n.t("thai_statement_import.errors.unreadable_pdf"), response.body
  end

  private
    def upload_statement(account_id: @account.id, result: @result)
      ThaiStatement.stubs(:parse).returns(result)

      patch import_upload_url(@import), params: { import: { account_id: account_id, import_file: statement_file } }
    end

    def statement_file
      file_fixture_upload("imports/sample_bank_statement.pdf", "application/pdf")
    end
end
