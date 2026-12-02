namespace :discourse do
  # Registers the forum as a plain confidential OAuth2 client, for Discourse's bundled
  # oauth2-basic login. Discourse settings that match it:
  #   oauth2_client_id: discourse, oauth2_client_secret: the secret printed here
  #   oauth2_authorize_url: <portal>/auth/oauth_authorize
  #   oauth2_token_url: <portal reachable from the Discourse container>/oauth/token
  #   oauth2_user_json_url: <same>/auth/user
  #   oauth2_send_auth_header: false, oauth2_send_auth_body: true (the portal reads
  #     client_secret from the form body, not HTTP basic auth)
  #   oauth2_json_user_id_path: id, oauth2_json_email_path: info.email,
  #   oauth2_json_username_path: extra.username, oauth2_json_name_path: extra.full_name
  desc "add the Discourse forum as an OAuth2 client (DISCOURSE_URL sets its callback)"
  task :add_oauth_client => :environment do
    discourse_url = (ENV['DISCOURSE_URL'].presence || 'http://localhost:4200').chomp('/')
    client = Client.where(app_id: 'discourse').first_or_create!(
      name: 'Discourse forum',
      app_secret: SecureRandom.uuid,
      client_type: Client::CONFIDENTIAL,
      site_url: discourse_url,
      redirect_uris: "#{discourse_url}/auth/oauth2_basic/callback"
    )
    puts "client_id: #{client.app_id}"
    puts "client_secret: #{client.app_secret}"
    puts "redirect_uris: #{client.redirect_uris}"
  end

  # Needs DISCOURSE_API_KEY, and DISCOURSE_API_URL when this server reaches Discourse at
  # another address than DISCOURSE_URL (see DiscourseAPI).
  desc "push a user's identity and class groups to Discourse: rake discourse:sync_user[login]"
  task :sync_user, [:login] => :environment do |_, args|
    user = User.find_by!(login: args[:login])
    puts "#{user.login}: pushed as #{DiscourseAPI.new.push_user(user)}"
  end
end
