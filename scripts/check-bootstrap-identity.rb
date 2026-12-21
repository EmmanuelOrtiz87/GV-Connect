# Rails runner regression: synthetic records only; all database changes roll back.
# Run: bundle exec rails runner /app/gv/check-bootstrap-identity.rb
require 'securerandom'
require 'stringio'

def bootstrap_identity_assert(condition, message)
  raise "FAIL: #{message}" unless condition
end

bootstrap_path = Rails.root.join('gv/provision.rb')
raise 'FAIL: pilot bootstrap unavailable' unless File.file?(bootstrap_path)
original_env = ENV.to_h.slice('GV_ADMIN_EMAIL', 'GV_ADMIN_PASSWORD', 'FRONTEND_URL', 'VC_INSTANCE')
original_delivery = ActionMailer::Base.perform_deliveries
original_queue = ActiveJob::Base.queue_adapter
original_stdout = $stdout
original_redis_delete = Redis::Alfred.method(:delete)
passed = false

begin
  ActionMailer::Base.perform_deliveries = false
  ActiveJob::Base.queue_adapter = :test
  # The bootstrap's onboarding cache deletion is outside the SQL transaction.
  # This runner process must not change installation state in Redis either.
  Redis::Alfred.define_singleton_method(:delete) { |_key| nil }
  $stdout = StringIO.new
  ENV['FRONTEND_URL'] = 'http://localhost:4200'
  ENV.delete('VC_INSTANCE')
  nonce = SecureRandom.hex(12)
  bootstrap_email = "bootstrap-#{nonce}@example.invalid"
  changed_email = "changed-#{nonce}@example.invalid"
  bootstrap_password = "Initial!9#{SecureRandom.hex(20)}"
  changed_password = "Changed!9#{SecureRandom.hex(20)}"
  ENV['GV_ADMIN_EMAIL'] = bootstrap_email
  ENV['GV_ADMIN_PASSWORD'] = bootstrap_password

  Rails.logger.silence do
    ActiveRecord::Base.transaction(requires_new: true) do
      account = Account.create!(name: "Bootstrap regression #{nonce}", locale: 'es')
      owner = User.new(name: 'Synthetic bootstrap regression', email: bootstrap_email,
                       password: bootstrap_password, confirmed_at: Time.current)
      owner.skip_confirmation_notification!
      owner.save!
      membership = AccountUser.create!(account: account, user: owner, role: :administrator)
      { 'GV_PILOT_ACCOUNT_ID' => account.id, 'GV_PILOT_ADMIN_ID' => owner.id }.each do |name, value|
        marker = InstallationConfig.find_or_initialize_by(name: name)
        marker.value = value
        marker.save!
      end

      load bootstrap_path
      bootstrap_identity_assert(account.users.pluck(:id) == [owner.id], 'initial bootstrap duplicated the synthetic administrator')
      owner.skip_reconfirmation!
      owner.update!(email: changed_email, password: changed_password)
      changed_digest = owner.reload.encrypted_password
      bootstrap_identity_assert(owner.valid_password?(changed_password), 'synthetic password change did not take effect')

      2.times do
        load bootstrap_path
        owner.reload
        bootstrap_identity_assert(account.reload.users.pluck(:id) == [owner.id], 'repeated bootstrap changed administrator identity or duplicated the user')
        bootstrap_identity_assert(AccountUser.find(membership.id).administrator?, 'repeated bootstrap changed administrator membership')
        bootstrap_identity_assert(owner.email == changed_email, 'repeated bootstrap reverted the changed email')
        bootstrap_identity_assert(owner.encrypted_password == changed_digest && owner.valid_password?(changed_password), 'repeated bootstrap changed the updated password')
        bootstrap_identity_assert(!owner.valid_password?(bootstrap_password), 'repeated bootstrap restored the old password')
        bootstrap_identity_assert(!User.exists?(email: bootstrap_email), 'repeated bootstrap recreated the old bootstrap user')
        bootstrap_identity_assert(InstallationConfig.find_by!(name: 'GV_PILOT_ACCOUNT_ID').value.to_s == account.id.to_s, 'repeated bootstrap changed the account marker')
        bootstrap_identity_assert(InstallationConfig.find_by!(name: 'GV_PILOT_ADMIN_ID').value.to_s == owner.id.to_s, 'repeated bootstrap changed the administrator marker')
      end
      passed = true
      raise ActiveRecord::Rollback
    end
    bootstrap_identity_assert(!Account.exists?(name: "Bootstrap regression #{nonce}"), 'synthetic account escaped rollback')
    bootstrap_identity_assert(!User.where(email: [bootstrap_email, changed_email]).exists?, 'synthetic user escaped rollback')
  end
ensure
  %w[GV_ADMIN_EMAIL GV_ADMIN_PASSWORD FRONTEND_URL VC_INSTANCE].each do |key|
    original_env.key?(key) ? ENV[key] = original_env[key] : ENV.delete(key)
  end
  ActionMailer::Base.perform_deliveries = original_delivery
  ActiveJob::Base.queue_adapter = original_queue
  Redis::Alfred.define_singleton_method(:delete, original_redis_delete)
  $stdout = original_stdout
end

raise 'FAIL: bootstrap regression did not finish' unless passed
puts 'PASS: repeated bootstrap preserves changed administrator identity and credentials; no duplicate; synthetic transaction rolled back'
