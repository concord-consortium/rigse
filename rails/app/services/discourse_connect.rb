# The portal as a DiscourseConnect provider: Discourse redirects here with a signed
# nonce, and the portal answers with a signed payload describing the signed-in user,
# including one Discourse group per class (and one per class for its teachers).
# Protocol: https://meta.discourse.org/t/discourseconnect-official-single-sign-on-for-discourse-sso/13045
class DiscourseConnect
  class Error < StandardError; end

  # Discourse group names follow its username rules (default max length 20), so
  # these stay short: "class-1234567-t" is 15 characters.
  def self.class_group(clazz)
    "class-#{clazz.id}"
  end

  def self.teacher_group(clazz)
    "class-#{clazz.id}-t"
  end

  # Everyone teaching an active class, across classes. Site-wide permissions that
  # Discourse grants per group, such as creating polls, name this one group.
  FACILITATORS_GROUP = 'facilitators'

  def self.configured?
    ENV['DISCOURSE_URL'].present? && ENV['DISCOURSE_CONNECT_SECRET'].present?
  end

  # Forum admins use paid staff seats on Discourse's hosted plans, so only the portal
  # logins named in DISCOURSE_ADMIN_LOGINS (comma-separated) become forum admins, whatever
  # their portal roles. Everyone else is sent as not an admin, which also revokes forum
  # admin from a login taken off the list, at its next sign-in or push.
  def initialize(secret: ENV['DISCOURSE_CONNECT_SECRET'], discourse_url: ENV['DISCOURSE_URL'],
                 admin_logins: ENV['DISCOURSE_ADMIN_LOGINS'])
    raise Error, "DiscourseConnect is not configured" if secret.blank? || discourse_url.blank?
    @secret = secret
    @discourse_url = discourse_url.chomp('/')
    @admin_logins = admin_logins.to_s.split(',').map { |login| login.strip.downcase }.reject(&:empty?)
  end

  attr_reader :discourse_url

  # Returns the nonce and return URL from Discourse's request, after checking its
  # signature and that the return URL points back at the configured forum.
  def parse_request(sso, sig)
    raise Error, "missing sso or sig" if sso.blank? || sig.blank?
    raise Error, "bad signature" unless ActiveSupport::SecurityUtils.secure_compare(sign(sso), sig.to_s)
    payload = Rack::Utils.parse_query(Base64.decode64(sso))
    nonce = payload['nonce']
    return_url = payload['return_sso_url']
    raise Error, "missing nonce" if nonce.blank?
    raise Error, "return_sso_url is not on #{@discourse_url}" unless return_url.to_s.start_with?("#{@discourse_url}/")
    { nonce: nonce, return_sso_url: return_url }
  end

  # The URL to send the browser back to Discourse with, signed in as user.
  def response_url(request, user)
    sso = Base64.strict_encode64(Rack::Utils.build_query(user_payload(user, request[:nonce])))
    uri = URI.parse(request[:return_sso_url])
    query = Rack::Utils.parse_query(uri.query).merge('sso' => sso, 'sig' => sign(sso))
    uri.query = Rack::Utils.build_query(query)
    uri.to_s
  end

  # The signed parameters for Discourse's admin sync_sso endpoint, which applies a user's
  # identity and groups without waiting for a sign-in (see DiscourseAPI#push_user).
  def sync_params(user)
    sso = Base64.strict_encode64(Rack::Utils.build_query(user_payload(user, nil).except('nonce')))
    { 'sso' => sso, 'sig' => sign(sso) }
  end

  # Portal students get placeholder addresses (User::NO_EMAIL_STRING), so Discourse
  # must never mail them. Their Discourse email preferences are set to never.
  def self.placeholder_email?(user)
    user.email.to_s.start_with?(User::NO_EMAIL_STRING)
  end

  NO_EMAIL_PREFERENCES = {
    'email_level' => 2,           # never
    'email_messages_level' => 2,  # never
    'email_digests' => false,
    'mailing_list_mode' => false
  }.freeze

  # Discourse's own entry point for starting a login and landing on return_path.
  def launch_url(return_path = '/')
    "#{@discourse_url}/session/sso?#{Rack::Utils.build_query('return_path' => return_path)}"
  end

  # Sent with Discourse's discourse_connect_overrides_groups setting on, `groups` is
  # the user's complete list: Discourse adds and removes memberships to match, but
  # only for groups that already exist there.
  def user_payload(user, nonce)
    {
      'nonce' => nonce,
      'external_id' => user.id.to_s,
      'email' => user.email,
      'username' => user.login,
      'name' => user.name,
      'groups' => groups_for(user).join(','),
      'admin' => @admin_logins.include?(user.login.to_s.downcase).to_s,
      'moderator' => 'false',
      'require_activation' => 'false',
      'suppress_welcome_message' => 'true'
    }
  end

  def groups_for(user)
    groups = []
    user.portal_student&.clazzes&.each do |clazz|
      groups << self.class.class_group(clazz) unless clazz.is_archived
    end
    user.portal_teacher&.clazzes&.each do |clazz|
      next if clazz.is_archived
      groups << self.class.class_group(clazz)
      groups << self.class.teacher_group(clazz)
      groups << FACILITATORS_GROUP
    end
    groups.uniq
  end

  private

  def sign(payload)
    OpenSSL::HMAC.hexdigest('sha256', @secret, payload)
  end
end
