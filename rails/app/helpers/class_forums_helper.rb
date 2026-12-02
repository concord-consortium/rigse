module ClassForumsHelper
  # The authoring JSON of an Activity Player activity, which lists its pages, or nil for
  # anything else (sequences, non-AP resources). The Forum page's page picker reads it in
  # the browser.
  def activity_pages_source(offering)
    runnable = offering.runnable
    return nil unless runnable.respond_to?(:url) && runnable.url.present?
    query = URI.parse(runnable.url).query or return nil
    source = Rack::Utils.parse_query(query)['activity']
    source if source.to_s.start_with?('https://')
  rescue URI::InvalidURIError
    nil
  end
end
