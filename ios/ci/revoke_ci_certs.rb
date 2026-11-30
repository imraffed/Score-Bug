# Revokes signing certificates that a previous CI run created through the App Store
# Connect API key. Each CI machine is new, so the private key of such a certificate is
# gone as soon as its run ends, and Xcode refuses to sign until the leftover is revoked.
# Certificates made any other way (for example in Xcode on a Mac) are never touched.
require 'base64'
require 'json'
require 'net/http'
require 'openssl'

b64 = ->(s) { Base64.urlsafe_encode64(s, padding: false) }
key = OpenSSL::PKey.read(File.read(ENV.fetch('ASC_KEY_FILE')))
now = Time.now.to_i
head = b64.(JSON.generate(alg: 'ES256', kid: ENV.fetch('ASC_KEY_ID'), typ: 'JWT'))
claims = b64.(JSON.generate(iss: ENV.fetch('ASC_ISSUER_ID'), iat: now, exp: now + 600, aud: 'appstoreconnect-v1'))
der = key.dsa_sign_asn1(OpenSSL::Digest::SHA256.digest("#{head}.#{claims}"))
raw = OpenSSL::ASN1.decode(der).value.map { |i| i.value.to_s(2).b.rjust(32, "\x00".b) }.join
token = "#{head}.#{claims}.#{b64.(raw)}"

http = Net::HTTP.new('api.appstoreconnect.apple.com', 443)
http.use_ssl = true
call = lambda do |req|
  req['Authorization'] = "Bearer #{token}"
  http.request(req)
end

res = call.(Net::HTTP::Get.new('/v1/certificates?limit=200'))
abort "Listing certificates failed: #{res.code} #{res.body[0, 300]}" unless res.code == '200'

JSON.parse(res.body)['data'].each do |cert|
  a = cert['attributes']
  from_ci = a['displayName'].to_s.include?('Created via API') || a['name'].to_s.include?('Created via API')
  puts "#{a['certificateType']}  expires #{a['expirationDate'].to_s[0, 10]}  #{from_ci ? 'CI-created' : 'kept'}"
  next unless from_ci
  del = call.(Net::HTTP::Delete.new("/v1/certificates/#{cert['id']}"))
  puts "  revoked: #{del.code}"
end
