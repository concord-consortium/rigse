# The few Discourse admin API calls the portal makes. DISCOURSE_API_KEY is an all-users
# admin key; DISCOURSE_API_URL is how this server reaches Discourse when that differs from
# the browser-facing DISCOURSE_URL (in local Docker, http://discourse).
class DiscourseAPI
  class Error < StandardError; end

  # Discourse category permissions: create topics, reply, and see; or see only.
  FULL = 1
  READ_ONLY = 3
  # Discourse group visibility: members and staff only.
  MEMBERS_ONLY = 2

  def self.configured?
    DiscourseConnect.configured? && ENV['DISCOURSE_API_KEY'].present?
  end

  def initialize(api_key: ENV['DISCOURSE_API_KEY'],
                 api_url: ENV['DISCOURSE_API_URL'].presence || ENV['DISCOURSE_URL'],
                 api_username: 'system')
    raise Error, "Discourse API is not configured" if api_key.blank? || api_url.blank?
    @api_key = api_key
    @api_url = api_url.chomp('/')
    @api_username = api_username
  end

  # Returns the id of the named group, creating it if needed. Members get trust level 1,
  # which lifts Discourse's new-user limits (3 replies per topic, 10 replies on the first
  # day, 2 links per post) that a class discussion would hit at once.
  def ensure_group(name, full_name)
    status, body = request(:get, "/groups/#{ERB::Util.url_encode(name)}.json")
    return body['group']['id'] if status == 200
    body = request!(:post, '/admin/groups.json', group: {
      name: name,
      full_name: full_name,
      visibility_level: MEMBERS_ONLY,
      members_visibility_level: MEMBERS_ONLY,
      mentionable_level: MEMBERS_ONLY,
      messageable_level: MEMBERS_ONLY,
      grant_trust_level: 1
    })
    body['basic_group']['id']
  end

  # A category only the given groups can see, moderated by moderating_group_id, with
  # nested replies as its default view. Returns its id.
  def create_category(name:, group_names:, moderating_group_id:, slug: nil, parent_id: nil)
    params = {
      name: name,
      color: '0088CC',
      text_color: 'FFFFFF',
      permissions: group_names.index_with { FULL },
      moderating_group_ids: [moderating_group_id],
      category_setting_attributes: { nested_replies_default: true }
    }
    params[:slug] = slug if slug
    params[:parent_category_id] = parent_id if parent_id
    request!(:post, '/categories.json', params)['category']['id']
  end

  # Changes any of a category's settings, such as name, permissions (group name to
  # FULL or READ_ONLY) or moderating_group_ids.
  def update_category(id, attributes)
    request!(:put, "/categories/#{id}.json", attributes)
  end

  # Sets category positions from a { category id => position } hash. Discourse shows them
  # in that order only with its fixed_category_positions setting on.
  def reorder_categories(positions)
    request!(:post, '/categories/reorder', mapping: positions.to_json)
  end

  # Deletes a category, returning false when Discourse refuses because it has topics.
  def delete_category(id)
    status, body = request(:delete, "/categories/#{id}.json")
    return true if status == 200
    return false if status == 403
    raise Error, "Discourse DELETE /categories/#{id}.json failed: #{status} #{body.to_s[0, 300]}"
  end

  # The id of the top-level category with this slug, or nil if there is none.
  def category_id_for_slug(slug)
    status, body = request(:get, "/c/#{ERB::Util.url_encode(slug)}/show.json")
    status == 200 ? body['category']['id'] : nil
  end

  # Applies a portal user's identity and class groups in Discourse now (creating the
  # Discourse user if needed), and turns Discourse mail off for placeholder emails.
  # Returns the Discourse username.
  def push_user(user, connect = DiscourseConnect.new)
    username = request!(:post, '/admin/users/sync_sso', connect.sync_params(user))['username']
    if DiscourseConnect.placeholder_email?(user)
      request!(:put, "/u/#{ERB::Util.url_encode(username)}.json", DiscourseConnect::NO_EMAIL_PREFERENCES)
    end
    username
  end

  private

  def request!(method, path, params = nil)
    status, body = request(method, path, params)
    raise Error, "Discourse #{method.upcase} #{path} failed: #{status} #{body.to_s[0, 300]}" unless status == 200
    body
  end

  def request(method, path, params = nil)
    uri = URI.parse("#{@api_url}#{path}")
    req = { get: Net::HTTP::Get, post: Net::HTTP::Post, put: Net::HTTP::Put, delete: Net::HTTP::Delete }.fetch(method).new(uri)
    req['Api-Key'] = @api_key
    req['Api-Username'] = @api_username
    req['Accept'] = 'application/json'
    if params
      req['Content-Type'] = 'application/json'
      req.body = params.to_json
    end
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == 'https',
                               open_timeout: 5, read_timeout: 20) { |http| http.request(req) }
    body = JSON.parse(response.body) rescue response.body
    [response.code.to_i, body]
  end
end
