# Single sign-on into the Discourse forum (see DiscourseConnect).
class DiscourseController < ApplicationController
  before_action :require_configured

  # GET /discourse/sso: Discourse sends the browser here to sign in.
  def sso
    if current_user.nil?
      redirect_to auth_login_path(after_sign_in_path: request.fullpath, app_name: 'the forum')
      return
    end
    connect = DiscourseConnect.new
    sso_request = connect.parse_request(params[:sso], params[:sig])
    redirect_to connect.response_url(sso_request, current_user), allow_other_host: true
  rescue DiscourseConnect::Error => e
    Rails.logger.warn("DiscourseConnect: #{e.message}")
    render plain: "Forum sign-in failed: #{e.message}", status: :bad_request
  end

  # GET /discourse/launch(?clazz_id=): opens the forum, on the class's category when
  # given one, signing the user in on the way.
  def launch
    if current_user.nil?
      redirect_to auth_login_path(after_sign_in_path: request.fullpath, app_name: 'the forum')
      return
    end
    connect = DiscourseConnect.new
    return_path = '/'
    if params[:clazz_id].present?
      clazz = Portal::Clazz.find(params[:clazz_id])
      unless clazz.is_user?(current_user) || clazz.students.include?(current_user.portal_student) || current_user.has_role?('admin')
        render plain: 'Not a member of this class', status: :forbidden
        return
      end
      return_path = "/c/#{DiscourseConnect.class_group(clazz)}"
    end
    redirect_to connect.launch_url(return_path), allow_other_host: true
  end

  private

  def require_configured
    head :not_found unless DiscourseConnect.configured?
  end
end
