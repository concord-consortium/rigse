require 'spec_helper'

RSpec.describe ClassForumProvisioner do
  include_context 'discourse configured'

  let(:teacher) { FactoryBot.create(:portal_teacher) }
  let(:clazz) { teacher.clazzes.first }
  let(:students) { [FactoryBot.create(:full_portal_student), FactoryBot.create(:full_portal_student)] }
  let(:api) { instance_double(DiscourseAPI) }
  let(:provisioner) { ClassForumProvisioner.new(clazz, api: api) }

  before do
    students.each { |s| s.clazzes << clazz }
    allow(api).to receive(:ensure_group).with("class-#{clazz.id}", anything).and_return(40)
    allow(api).to receive(:ensure_group).with("class-#{clazz.id}-t", anything).and_return(41)
    allow(api).to receive(:create_category).and_return(5)
    allow(api).to receive(:category_id_for_slug).and_return(nil)
    allow(api).to receive(:update_category)
    allow(api).to receive(:reorder_categories)
    allow(api).to receive(:push_user)
    allow(DiscourseSyncClassJob).to receive(:perform_later)
  end

  describe '#enable!' do
    it 'creates the groups and a private parent category, and records their ids' do
      forum = provisioner.enable!
      expect(api).to have_received(:create_category).with(
        name: clazz.name, slug: "class-#{clazz.id}",
        group_names: ["class-#{clazz.id}", "class-#{clazz.id}-t"], moderating_group_id: 41)
      expect(forum.reload.attributes.slice('discourse_category_id', 'discourse_group_id', 'discourse_teacher_group_id'))
        .to eq('discourse_category_id' => 5, 'discourse_group_id' => 40, 'discourse_teacher_group_id' => 41)
    end

    it 'queues a push of the whole class to Discourse' do
      provisioner.enable!
      expect(DiscourseSyncClassJob).to have_received(:perform_later).with(clazz.id)
    end

    it 'takes over a category already in Discourse under the class slug' do
      allow(api).to receive(:category_id_for_slug).with("class-#{clazz.id}").and_return(9)
      forum = provisioner.enable!
      expect(api).not_to have_received(:create_category)
      expect(api).to have_received(:update_category).with(
        9, permissions: { "class-#{clazz.id}" => 1, "class-#{clazz.id}-t" => 1 }, moderating_group_ids: [41])
      expect(forum.discourse_category_id).to eq(9)
    end

    it 'does nothing for a class whose forum is already on' do
      provisioner.enable!
      provisioner.enable!
      expect(api).to have_received(:create_category).once
      expect(Portal::ClassForum.where(clazz_id: clazz.id).count).to eq(1)
    end
  end

  describe '#add_forum!' do
    before { provisioner.enable! }

    it 'creates a subcategory under the class category and keeps the forums in order' do
      allow(api).to receive(:create_category).with(hash_including(name: 'Introductions')).and_return(6)
      allow(api).to receive(:create_category).with(hash_including(name: 'Hurricane A')).and_return(7)
      provisioner.add_forum!(' Introductions ')
      provisioner.add_forum!('Hurricane A')
      expect(api).to have_received(:create_category).with(hash_including(name: 'Hurricane A', parent_id: 5, moderating_group_id: 41))
      expect(clazz.class_forum.categories.map { |c| [c.name, c.discourse_category_id, c.position] })
        .to eq([['Introductions', 6, 0], ['Hurricane A', 7, 1]])
    end

    it 'calls Discourse for no blank name' do
      category = provisioner.add_forum!('  ')
      expect(category).not_to be_persisted
      expect(api).to have_received(:create_category).once # the parent, from enable!
    end
  end

  describe '#sync_members' do
    it 'pushes the teacher and every student to Discourse' do
      provisioner.sync_members
      expect(api).to have_received(:push_user).exactly(3).times
      [teacher.user, *students.map(&:user)].each { |u| expect(api).to have_received(:push_user).with(u) }
    end
  end

  describe '#rename_forum!' do
    it 'renames the Discourse category and the record' do
      provisioner.enable!
      allow(api).to receive(:create_category).and_return(6)
      category = provisioner.add_forum!('Intro')
      provisioner.rename_forum!(category, 'Introductions')
      expect(api).to have_received(:update_category).with(6, name: 'Introductions')
      expect(category.reload.name).to eq('Introductions')
    end
  end

  describe '#move_forum!' do
    before do
      provisioner.enable!
      allow(api).to receive(:create_category).and_return(6, 7, 8)
      %w[A B C].each { |name| provisioner.add_forum!(name) }
    end

    let(:names) { -> { clazz.class_forum.categories.reload.map(&:name) } }

    it 'swaps a forum with its neighbor and sends every position to Discourse' do
      provisioner.move_forum!(clazz.class_forum.categories.find_by(name: 'C'), -1)
      expect(names.call).to eq(%w[A C B])
      expect(api).to have_received(:reorder_categories).with({ 6 => 0, 8 => 1, 7 => 2 })
    end

    it 'leaves the ends alone' do
      provisioner.move_forum!(clazz.class_forum.categories.find_by(name: 'A'), -1)
      provisioner.move_forum!(clazz.class_forum.categories.find_by(name: 'C'), 1)
      expect(names.call).to eq(%w[A B C])
    end
  end

  describe '#delete_forum!' do
    let(:category) do
      provisioner.enable!
      allow(api).to receive(:create_category).and_return(6)
      provisioner.add_forum!('Hurricane A')
    end

    it 'deletes an empty forum in Discourse and the portal' do
      allow(api).to receive(:delete_category).with(6).and_return(true)
      expect(provisioner.delete_forum!(category)).to be true
      expect(Portal::ClassForumCategory.exists?(category.id)).to be false
    end

    it 'keeps a forum that Discourse refuses to delete' do
      allow(api).to receive(:delete_category).with(6).and_return(false)
      expect(provisioner.delete_forum!(category)).to be false
      expect(Portal::ClassForumCategory.exists?(category.id)).to be true
    end
  end

  describe '#close_forum! and #reopen_forum!' do
    let(:category) do
      provisioner.enable!
      allow(api).to receive(:create_category).and_return(6)
      provisioner.add_forum!('Hurricane A')
    end

    it 'makes the forum read-only for the class but not its teachers, then restores it' do
      provisioner.close_forum!(category)
      expect(api).to have_received(:update_category).with(
        6, permissions: { "class-#{clazz.id}" => DiscourseAPI::READ_ONLY, "class-#{clazz.id}-t" => DiscourseAPI::FULL })
      expect(category.reload).to be_closed

      provisioner.reopen_forum!(category)
      expect(api).to have_received(:update_category).with(
        6, permissions: { "class-#{clazz.id}" => DiscourseAPI::FULL, "class-#{clazz.id}-t" => DiscourseAPI::FULL })
      expect(category.reload).not_to be_closed
    end
  end
end
