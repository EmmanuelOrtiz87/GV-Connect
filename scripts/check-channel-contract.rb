# Real provider + incoming job against a local Meta-compatible HTTP fixture. No bot required.
raise 'Contract test restricted to a recovery lab' unless ENV.fetch('FRONTEND_URL').match?(%r{\Ahttp://127\.0\.0\.1:\d+\z})
require 'socket'
require 'uri'
require 'stringio'
server=TCPServer.new('127.0.0.1',0)
requests=[]
run_id=SecureRandom.hex(8)
response_mode={code:200}
transport=Thread.new do
  loop do
    socket=server.accept
    first=socket.gets; break unless first
    verb,path,_=first.split(' ');headers={}
    while (line=socket.gets) && line!="\r\n"
      key,value=line.split(':',2);headers[key.downcase]=value.strip
    end
    body=headers['content-length'] ? socket.read(headers['content-length'].to_i) : ''
    requests << {verb:verb,path:path,headers:headers,body:body.empty? ? nil : JSON.parse(body)}
    payload = if path.include?('phone_numbers')
      {data:[{id:'gv-contract-phone'}]}
    elsif verb=='GET'
      {data:[{name:'gv_welcome',status:'APPROVED',language:'es',components:[]}]}
    else
      {messaging_product:'whatsapp',messages:[{id:"wamid.gv-contract-#{run_id}-#{requests.size}"}]}
    end
    payload={error:{message:'Synthetic provider rejection',code:response_mode[:code]}} unless response_mode[:code]==200
    data=JSON.generate(payload)
    socket.write("HTTP/1.1 #{response_mode[:code]} Fixture\r\nContent-Type: application/json\r\nContent-Length: #{data.bytesize}\r\nConnection: close\r\n\r\n#{data}");socket.close
  end
rescue IOError,Errno::EBADF
end
previous=ENV['WHATSAPP_CLOUD_BASE_URL'];ENV['WHATSAPP_CLOUD_BASE_URL']="http://127.0.0.1:#{server.addr[1]}"
report={}
begin
ApplicationRecord.transaction do
  account=Account.first!; token=SecureRandom.hex(24);secret=SecureRandom.hex(24)
  config={'api_key'=>token,'app_secret'=>secret,'webhook_verify_token'=>SecureRandom.hex(16),'business_account_id'=>'gv-contract-business','phone_number_id'=>'gv-contract-phone','source'=>'manual_setup_v2','recipient_aliases'=>JSON.generate('19995550400'=>'19995550401')}
  connection=ApplicationRecord.connection
  encoded=Channel::Whatsapp.type_for_attribute('provider_config').serialize(config)
  id=connection.select_value("INSERT INTO channel_whatsapp (account_id,phone_number,provider,provider_config,created_at,updated_at) VALUES (#{account.id},'+19995550399','whatsapp_cloud',#{connection.quote(encoded)}::jsonb,NOW(),NOW()) RETURNING id")
  channel=Channel::Whatsapp.find(id)
  inbox=Inbox.create!(account:account,channel:channel,name:'GV transport contract — synthetic')
  service=channel.provider_service
  channel.provider_config['calling_enabled']=true
  raise 'Provider credential validation failed' unless service.validate_provider_config?
  payload={object:'whatsapp_business_account',entry:[{id:'gv-contract-business',changes:[{field:'messages',value:{messaging_product:'whatsapp',metadata:{display_phone_number:'19995550399',phone_number_id:'gv-contract-phone'},contacts:[{wa_id:'19995550400',profile:{name:'Cliente sintético'}}],messages:[{from:'19995550400',id: 'wamid.gv-contract-incoming-'+run_id,timestamp:Time.now.to_i.to_s,type:'text',text:{body:'Hola, necesito atención. Prueba sintética áéí 😊'}}]}}]}]}.with_indifferent_access
  controller=Webhooks::WhatsappController.new
  controller.instance_variable_set(:@whatsapp_channel,channel)
  request=ActionDispatch::TestRequest.create;body=payload.to_json
  request.env['RAW_POST_DATA']=body;request.env['HTTP_X_HUB_SIGNATURE_256']='sha256='+OpenSSL::HMAC.hexdigest('SHA256',secret,body)
  controller.request=request
  raise 'Signed inbound payload rejected' unless controller.send(:valid_meta_signature?)
  Webhooks::WhatsappEventsJob.perform_now(payload)
  Webhooks::WhatsappEventsJob.perform_now(payload)
  incoming=Message.find_by!(source_id:'wamid.gv-contract-incoming-'+run_id)
  raise 'Duplicate inbound created' unless Message.where(source_id:incoming.source_id).count==1
  raise 'Wrong inbox for inbound' unless incoming.inbox_id==inbox.id
  outgoing=incoming.conversation.messages.create!(account:account,inbox:inbox,message_type: :outgoing,content:'Respuesta humana sintética; no bot',sender:account.users.first)
  external=service.send_message('19995550400',outgoing)
  raise 'Outgoing transport failed' unless external.start_with?('wamid.gv-contract-')
  outgoing.update_columns(source_id:external,status:0)
  template=service.send_template('19995550400',{name:'gv_welcome',lang_code:'es',processed_params:{}},outgoing)
  raise 'Template transport failed' unless template.start_with?('wamid.gv-contract-')
  status_payload=payload.deep_dup;value=status_payload[:entry][0][:changes][0][:value];value.delete(:messages);value.delete(:contacts);value[:statuses]=[{id:external,status:'delivered',timestamp:Time.now.to_i.to_s,recipient_id:'19995550400'}]
  Webhooks::WhatsappEventsJob.perform_now(status_payload)
  raise 'Delivery status not applied' unless outgoing.reload.delivered?
  response_mode[:code]=429
  raise 'Provider rate limit not recorded' unless service.send_message('19995550400',outgoing).nil? && outgoing.reload.failed?
  response_mode[:code]=200
  raise 'Retry after provider recovery failed' unless service.send_message('19995550400',outgoing).start_with?('wamid.gv-contract-')
  response_mode[:code]=401
  raise 'Invalid credential response accepted' if service.validate_provider_config?
  response_mode[:code]=200
  aliases_before = channel.provider_config['recipient_aliases']
  channel.provider_config['recipient_aliases']='{invalid'
  raise 'Malformed recipient aliases were accepted by provider validation' if service.validate_provider_config?
  channel.provider_config['recipient_aliases']=aliases_before
  raise "Mixed API versions remain: #{requests.map { |r| URI.parse(r[:path]).path }.uniq.join(',')}" unless requests.all?{|r|r[:path].start_with?("/#{GvWhatsappGraph.version}/")}
  raise 'Token leaked into URL' if requests.any?{|r|r[:path].include?(token)}
  raise 'Wrong provider auth header' unless requests.all?{|r|r[:headers]['authorization']=="Bearer #{token}"}
  raise 'Wrong outgoing wire format' unless requests.any?{|r|r[:body]&.dig('type')=='text'&&r[:body]['to']=='19995550401'}
  raise 'Alias changed canonical identity' unless incoming.conversation.contact_inbox.source_id=='19995550400'
  raise 'Alias produced another conversation' unless inbox.conversations.count==1
  report={signedInbound:true,inboundPersisted:true,inboxRouting:true,deduplicated:true,humanReply:true,templateTransport:true,deliveryStatus:true,providerRejectionRecorded:true,manualRetryAfterRecovery:true,invalidCredentialRejected:true,recipientAliases:true,canonicalIdentityPreserved:true,uniformGraphVersion:GvWhatsappGraph.version,requestCount:requests.size,noTokensInUrls:true,syntheticTransactionRolledBack:true,botsRequired:false}
  raise ActiveRecord::Rollback
end
raise 'Contract fixture leaked' if Channel::Whatsapp.exists?(phone_number:'+19995550399')
puts 'GV_CHANNEL_CONTRACT='+report.to_json
ensure
  previous.nil? ? ENV.delete('WHATSAPP_CLOUD_BASE_URL') : ENV['WHATSAPP_CLOUD_BASE_URL']=previous
  server.close;transport.kill;transport.join
end
