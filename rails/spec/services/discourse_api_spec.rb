require 'spec_helper'

RSpec.describe DiscourseAPI do
  include_context 'discourse configured'

  let(:api) { DiscourseAPI.new }
  let(:base) { 'http://forum.internal' }
  let(:json) { { 'Content-Type' => 'application/json' } }

  describe '#ensure_group' do
    it 'returns an existing group without creating one' do
      stub_request(:get, "#{base}/groups/class-7.json").to_return(status: 200, headers: json, body: { group: { id: 40 } }.to_json)
      create = stub_request(:post, "#{base}/admin/groups.json")
      expect(api.ensure_group('class-7', 'Class 7')).to eq(40)
      expect(create).not_to have_been_requested
    end

    it 'creates a missing group that grants trust level 1, sending the API key' do
      stub_request(:get, "#{base}/groups/class-7.json").to_return(status: 404, headers: json, body: '{}')
      create = stub_request(:post, "#{base}/admin/groups.json")
        .with(headers: { 'Api-Key' => 'test-key', 'Api-Username' => 'system' },
              body: hash_including('group' => hash_including('name' => 'class-7', 'grant_trust_level' => 1, 'visibility_level' => 2)))
        .to_return(status: 200, headers: json, body: { basic_group: { id: 41 } }.to_json)
      expect(api.ensure_group('class-7', 'Class 7')).to eq(41)
      expect(create).to have_been_requested
    end
  end

  describe '#create_category' do
    it 'limits the category to the given groups, with moderators and nested replies' do
      create = stub_request(:post, "#{base}/categories.json")
        .with(body: hash_including(
          'name' => 'Hurricane A', 'parent_category_id' => 5,
          'permissions' => { 'class-7' => 1, 'class-7-t' => 1 },
          'moderating_group_ids' => [41],
          'category_setting_attributes' => { 'nested_replies_default' => true }))
        .to_return(status: 200, headers: json, body: { category: { id: 9 } }.to_json)
      id = api.create_category(name: 'Hurricane A', group_names: %w[class-7 class-7-t], moderating_group_id: 41, parent_id: 5)
      expect(id).to eq(9)
      expect(create).to have_been_requested
    end

    it 'raises with the status when Discourse refuses' do
      stub_request(:post, "#{base}/categories.json").to_return(status: 422, headers: json, body: { errors: ['Slug taken'] }.to_json)
      expect { api.create_category(name: 'X', group_names: [], moderating_group_id: 1) }
        .to raise_error(DiscourseAPI::Error, /422.*Slug taken/)
    end
  end

  describe '#category_id_for_slug' do
    it 'returns the id of an existing category, or nil' do
      stub_request(:get, "#{base}/c/class-7/show.json").to_return(status: 200, headers: json, body: { category: { id: 9 } }.to_json)
      stub_request(:get, "#{base}/c/class-8/show.json").to_return(status: 404, headers: json, body: '{}')
      expect(api.category_id_for_slug('class-7')).to eq(9)
      expect(api.category_id_for_slug('class-8')).to be_nil
    end
  end

  describe '#update_category' do
    it 'sends the given attributes' do
      update = stub_request(:put, "#{base}/categories/9.json")
        .with(body: { 'permissions' => { 'class-7' => 3 } })
        .to_return(status: 200, headers: json, body: '{}')
      api.update_category(9, permissions: { 'class-7' => DiscourseAPI::READ_ONLY })
      expect(update).to have_been_requested
    end
  end

  describe '#reorder_categories' do
    it 'sends the positions as a JSON mapping' do
      reorder = stub_request(:post, "#{base}/categories/reorder")
        .with(body: { 'mapping' => { '6' => 0, '7' => 1 }.to_json })
        .to_return(status: 200, headers: json, body: '{}')
      api.reorder_categories(6 => 0, 7 => 1)
      expect(reorder).to have_been_requested
    end
  end

  describe '#delete_category' do
    it 'is true when deleted, false when refused for having topics, and raises otherwise' do
      stub_request(:delete, "#{base}/categories/6.json").to_return(status: 200, headers: json, body: '{}')
      stub_request(:delete, "#{base}/categories/7.json").to_return(status: 403, headers: json, body: '{}')
      stub_request(:delete, "#{base}/categories/8.json").to_return(status: 500, body: 'oops')
      expect(api.delete_category(6)).to be true
      expect(api.delete_category(7)).to be false
      expect { api.delete_category(8) }.to raise_error(DiscourseAPI::Error, /500/)
    end
  end

  describe '#push_user' do
    let(:sync) do
      stub_request(:post, "#{base}/admin/users/sync_sso")
        .with { |req| JSON.parse(req.body).keys.sort == %w[sig sso] }
        .to_return(status: 200, headers: json, body: { username: 'pushed' }.to_json)
    end
    let(:prefs) do
      stub_request(:put, "#{base}/u/pushed.json")
        .with(body: hash_including('email_level' => 2, 'email_messages_level' => 2, 'email_digests' => false))
        .to_return(status: 200, headers: json, body: '{}')
    end

    it 'syncs a user with a placeholder email and turns their Discourse mail off' do
      sync; prefs
      user = FactoryBot.create(:user, email: "#{User::NO_EMAIL_STRING}abc@#{User::NO_EMAIL_DOMAIN}")
      expect(api.push_user(user)).to eq('pushed')
      expect(sync).to have_been_requested
      expect(prefs).to have_been_requested
    end

    it 'leaves mail alone for a user with a real email' do
      sync; prefs
      user = FactoryBot.create(:user, email: 'real.person@example.com')
      api.push_user(user)
      expect(sync).to have_been_requested
      expect(prefs).not_to have_been_requested
    end
  end
end
