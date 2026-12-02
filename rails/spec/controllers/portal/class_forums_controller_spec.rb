require 'spec_helper'

RSpec.describe Portal::ClassForumsController, type: :controller do
  include_context 'discourse configured'

  let(:teacher) { FactoryBot.create(:portal_teacher) }
  let(:clazz) { teacher.clazzes.first }
  let(:provisioner) { instance_double(ClassForumProvisioner) }

  before { allow(ClassForumProvisioner).to receive(:new).with(clazz).and_return(provisioner) }

  context 'as the class teacher' do
    before { sign_in teacher.user }

    it 'shows the page with a button to turn the forum on' do
      get :show, params: { clazz_id: clazz.id }
      expect(response).to have_http_status(:ok)
    end

    it 'turns the forum on' do
      expect(provisioner).to receive(:enable!)
      post :create, params: { clazz_id: clazz.id }
      expect(response).to redirect_to(portal_clazz_forum_path(clazz))
      expect(flash[:notice]).to match(/on for this class/)
    end

    it 'reports a Discourse failure without raising' do
      allow(provisioner).to receive(:enable!).and_raise(DiscourseAPI::Error, 'boom')
      post :create, params: { clazz_id: clazz.id }
      expect(response).to redirect_to(portal_clazz_forum_path(clazz))
      expect(flash[:alert]).to match(/could not be updated/)
    end

    it 'adds a forum' do
      category = Portal::ClassForumCategory.new(name: 'Hurricane A')
      allow(category).to receive(:persisted?).and_return(true)
      expect(provisioner).to receive(:add_forum!).with('Hurricane A').and_return(category)
      post :add_forum, params: { clazz_id: clazz.id, name: 'Hurricane A' }
      expect(flash[:notice]).to eq('Added the Hurricane A forum.')
    end

    it 'renames only a forum of this class' do
      forum = clazz.create_class_forum!(discourse_category_id: 5, discourse_group_id: 40, discourse_teacher_group_id: 41)
      category = forum.categories.create!(name: 'Intro', discourse_category_id: 6)
      expect(provisioner).to receive(:rename_forum!).with(category, 'Introductions').and_return(category)
      patch :rename_forum, params: { clazz_id: clazz.id, category_id: category.id, name: 'Introductions' }
      expect(response).to redirect_to(portal_clazz_forum_path(clazz))

      other = FactoryBot.create(:portal_teacher).clazzes.first
      other_forum = other.create_class_forum!(discourse_category_id: 8, discourse_group_id: 50, discourse_teacher_group_id: 51)
      other_category = other_forum.categories.create!(name: 'Theirs', discourse_category_id: 9)
      patch :rename_forum, params: { clazz_id: clazz.id, category_id: other_category.id, name: 'Mine now' }
      expect(response).to have_http_status(:not_found)
      expect(other_category.reload.name).to eq('Theirs')
    end

    it 'closes and reopens only a forum of this class' do
      forum = clazz.create_class_forum!(discourse_category_id: 5, discourse_group_id: 40, discourse_teacher_group_id: 41)
      category = forum.categories.create!(name: 'Intro', discourse_category_id: 6)
      expect(provisioner).to receive(:close_forum!).with(category)
      post :close_forum, params: { clazz_id: clazz.id, category_id: category.id }
      expect(flash[:notice]).to eq('Closed the Intro forum.')
      expect(provisioner).to receive(:reopen_forum!).with(category)
      post :reopen_forum, params: { clazz_id: clazz.id, category_id: category.id }
      expect(flash[:notice]).to eq('Reopened the Intro forum.')

      other = FactoryBot.create(:portal_teacher).clazzes.first
      other_category = other.create_class_forum!(discourse_category_id: 8, discourse_group_id: 50, discourse_teacher_group_id: 51)
                            .categories.create!(name: 'Theirs', discourse_category_id: 9)
      post :close_forum, params: { clazz_id: clazz.id, category_id: other_category.id }
      expect(response).to have_http_status(:not_found)
    end

    it 'moves a forum up or down' do
      forum = clazz.create_class_forum!(discourse_category_id: 5, discourse_group_id: 40, discourse_teacher_group_id: 41)
      category = forum.categories.create!(name: 'Intro', discourse_category_id: 6)
      expect(provisioner).to receive(:move_forum!).with(category, -1)
      post :move_forum, params: { clazz_id: clazz.id, category_id: category.id, direction: 'up' }
      expect(provisioner).to receive(:move_forum!).with(category, 1)
      post :move_forum, params: { clazz_id: clazz.id, category_id: category.id, direction: 'down' }
    end

    it 'deletes an empty forum and explains when one has posts' do
      forum = clazz.create_class_forum!(discourse_category_id: 5, discourse_group_id: 40, discourse_teacher_group_id: 41)
      category = forum.categories.create!(name: 'Intro', discourse_category_id: 6)
      allow(provisioner).to receive(:delete_forum!).with(category).and_return(true, false)
      delete :delete_forum, params: { clazz_id: clazz.id, category_id: category.id }
      expect(flash[:notice]).to eq('Deleted the Intro forum.')
      delete :delete_forum, params: { clazz_id: clazz.id, category_id: category.id }
      expect(flash[:alert]).to match(/has posts.*Close it instead/)
    end

    context 'with the forum on' do
      render_views

      it 'lists a copyable launch link for each assignment' do
        clazz.create_class_forum!(discourse_category_id: 5, discourse_group_id: 40, discourse_teacher_group_id: 41)
        offering = FactoryBot.create(:portal_offering, clazz: clazz, runnable: FactoryBot.create(:external_activity, name: 'Hurricane Tracker'))
        get :show, params: { clazz_id: clazz.id }
        expect(response.body).to include(offering.name)
        expect(response.body).to include("/portal/offerings/#{offering.id}.run_resource_html")
      end

      it 'offers a page picker for an Activity Player activity only' do
        clazz.create_class_forum!(discourse_category_id: 5, discourse_group_id: 40, discourse_teacher_group_id: 41)
        source = 'https://authoring.example.org/api/v1/activities/7.json'
        ap = FactoryBot.create(:external_activity, name: 'AP One', url: "https://ap.example.org/?activity=#{CGI.escape(source)}")
        other = FactoryBot.create(:external_activity, name: 'Other', url: 'https://example.org/sim.html')
        FactoryBot.create(:portal_offering, clazz: clazz, runnable: ap)
        FactoryBot.create(:portal_offering, clazz: clazz, runnable: other)
        get :show, params: { clazz_id: clazz.id }
        pickers = Nokogiri::HTML(response.body).css('select.forum-link-page')
        expect(pickers.map { |s| s['data-pages-url'] }).to eq([source])
      end
    end
  end

  context 'as a student in the class' do
    let(:student) { FactoryBot.create(:full_portal_student) }

    before do
      student.clazzes << clazz
      sign_in student.user
    end

    it 'cannot turn the forum on' do
      expect(ClassForumProvisioner).not_to receive(:new)
      post :create, params: { clazz_id: clazz.id }
      expect(response).to have_http_status(:redirect)
      expect(response).not_to redirect_to(portal_clazz_forum_path(clazz))
    end
  end

  context 'when Discourse is not configured' do
    before do
      ENV['DISCOURSE_API_KEY'] = nil
      sign_in teacher.user
    end

    it 'is not found' do
      get :show, params: { clazz_id: clazz.id }
      expect(response).to have_http_status(:not_found)
    end
  end
end
