DISCOURSE_ENV_KEYS = %w[DISCOURSE_URL DISCOURSE_CONNECT_SECRET DISCOURSE_API_KEY DISCOURSE_API_URL DISCOURSE_ADMIN_LOGINS].freeze

def with_discourse_env(values)
  saved = DISCOURSE_ENV_KEYS.index_with { |k| ENV[k] }
  DISCOURSE_ENV_KEYS.each { |k| ENV[k] = values[k] }
  yield
ensure
  saved.each { |k, v| ENV[k] = v }
end

# Every example runs without the forum configured, whatever the shell running the suite
# has set, unless it opts in with include_context 'discourse configured'.
RSpec.configure do |config|
  config.around do |example|
    with_discourse_env({}) { example.run }
  end
end

RSpec.shared_context 'discourse configured' do
  around do |example|
    with_discourse_env(
      'DISCOURSE_URL' => 'http://forum.test',
      'DISCOURSE_CONNECT_SECRET' => 'test-secret',
      'DISCOURSE_API_KEY' => 'test-key',
      'DISCOURSE_API_URL' => 'http://forum.internal'
    ) { example.run }
  end
end
