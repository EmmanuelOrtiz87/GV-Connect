require 'minitest/autorun'
require_relative '../overlay/gv_recipient_aliases'

class RecipientAliasesTest < Minitest::Test
  class Provider
    attr_accessor :whatsapp_channel
    def recipient_params(identifier)
      identifier.start_with?('BR.') ? { recipient: identifier } : { to: identifier }
    end
    prepend GvWhatsappRecipientAliases
  end
  def provider(config)
    Provider.new.tap { |p| p.whatsapp_channel = Struct.new(:provider_config).new(config) }
  end
  def test_explicit_alias_changes_only_provider_destination
    source = '19995550101'
    p = provider('recipient_aliases' => JSON.generate(source => '19995550202'))
    assert_equal({ to: '19995550202' }, p.recipient_params(source))
    assert_equal '19995550101', source
    assert_equal({ to: '19995550303' }, p.recipient_params('19995550303'))
  end
  def test_other_channel_and_bsuid_remain_unchanged
    assert_equal({ to: '19995550101' }, provider({}).recipient_params('19995550101'))
    assert_equal({ recipient: 'BR.123456789' }, provider({}).recipient_params('BR.123456789'))
  end
  def test_invalid_aliases_fail_closed_without_secret_details
    ['{secret', '[]', JSON.generate('19995550101' => 'https://evil.invalid'),
     JSON.generate('19995550101' => '19995550202', '19995550303' => '19995550202'),
     JSON.generate('19995550101' => '19995550202', '19995550202' => '19995550303')].each do |value|
      error = assert_raises(GvRecipientAliases::InvalidConfiguration) { GvRecipientAliases.parse(value) }
      refute_includes error.message, value
    end
  end
  def test_bidirectional_identity_alias_is_rejected
    assert_raises(GvRecipientAliases::InvalidConfiguration) do
      GvRecipientAliases.parse(JSON.generate('19995550101' => '19995550202', '19995550202' => '19995550101'))
    end
  end
end
