require 'spec_helper'

RSpec.describe DiscourseConnect do
  let(:secret) { 'test-secret' }
  let(:discourse_url) { 'http://forum.test' }
  let(:connect) { DiscourseConnect.new(secret: secret, discourse_url: discourse_url) }

  def signed_request(payload, key = secret)
    sso = Base64.strict_encode64(Rack::Utils.build_query(payload))
    [sso, OpenSSL::HMAC.hexdigest('sha256', key, sso)]
  end

  describe '#parse_request' do
    let(:payload) { { 'nonce' => 'abc', 'return_sso_url' => "#{discourse_url}/session/sso_login" } }

    it 'returns the nonce and return URL of a correctly signed request' do
      expect(connect.parse_request(*signed_request(payload)))
        .to eq(nonce: 'abc', return_sso_url: "#{discourse_url}/session/sso_login")
    end

    it 'refuses a request signed with another secret' do
      expect { connect.parse_request(*signed_request(payload, 'other')) }
        .to raise_error(DiscourseConnect::Error, /signature/)
    end

    it 'refuses a return URL on another host, including a lookalike prefix' do
      ['http://evil.test/session/sso_login', 'http://forum.test.evil.test/session/sso_login'].each do |url|
        expect { connect.parse_request(*signed_request(payload.merge('return_sso_url' => url))) }
          .to raise_error(DiscourseConnect::Error, /return_sso_url/)
      end
    end

    it 'refuses a request without a nonce' do
      expect { connect.parse_request(*signed_request(payload.except('nonce'))) }
        .to raise_error(DiscourseConnect::Error, /nonce/)
    end
  end

  describe 'groups' do
    let(:teacher) { FactoryBot.create(:portal_teacher) }
    let(:taught) { teacher.clazzes.first }
    let(:archived) { FactoryBot.create(:portal_clazz, is_archived: true) }
    let(:student) { FactoryBot.create(:full_portal_student) }

    before do
      teacher.clazzes << archived
      student.clazzes << taught
      student.clazzes << archived
    end

    it 'gives a teacher the member and teacher groups of each active class' do
      expect(teacher.clazzes.size).to eq(2)
      expect(connect.groups_for(teacher.user)).to eq(["class-#{taught.id}", "class-#{taught.id}-t", "facilitators"])
    end

    it 'leaves a teacher whose classes are all archived out of facilitators' do
      taught.update!(is_archived: true)
      expect(connect.groups_for(teacher.user)).to eq([])
    end

    it 'gives a student only the member group of each active class' do
      expect(student.clazzes.size).to eq(2)
      expect(connect.groups_for(student.user)).to eq(["class-#{taught.id}"])
    end

    it 'signs a response that carries the nonce, identity and groups back to Discourse' do
      request = { nonce: 'abc', return_sso_url: "#{discourse_url}/session/sso_login?x=1" }
      uri = URI.parse(connect.response_url(request, student.user))
      expect("#{uri.scheme}://#{uri.host}#{uri.path}").to eq("#{discourse_url}/session/sso_login")
      query = Rack::Utils.parse_query(uri.query)
      expect(query['x']).to eq('1')
      expect(query['sig']).to eq(OpenSSL::HMAC.hexdigest('sha256', secret, query['sso']))
      sent = Rack::Utils.parse_query(Base64.decode64(query['sso']))
      expect(sent).to include(
        'nonce' => 'abc',
        'external_id' => student.user.id.to_s,
        'email' => student.user.email,
        'groups' => "class-#{taught.id}",
        'require_activation' => 'false'
      )
    end
  end

  describe 'admin' do
    let(:portal_admin) { FactoryBot.create(:user, login: 'site_admin').tap { |u| u.add_role('admin') } }
    let(:named) { FactoryBot.create(:user, login: 'Forum_Lead') }
    let(:connect) do
      DiscourseConnect.new(secret: secret, discourse_url: discourse_url, admin_logins: ' forum_lead , other ')
    end

    it 'makes only the named logins forum admins, whatever their portal roles' do
      expect(portal_admin).to have_role('admin')
      expect(connect.user_payload(portal_admin, 'n')['admin']).to eq('false')
      expect(connect.user_payload(named, 'n')['admin']).to eq('true')
    end

    it 'makes no one a forum admin when no logins are named' do
      plain = DiscourseConnect.new(secret: secret, discourse_url: discourse_url, admin_logins: nil)
      expect(plain.user_payload(portal_admin, 'n')['admin']).to eq('false')
    end
  end
end
