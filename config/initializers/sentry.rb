Sentry.init do |config|
  config.dsn = 'https://1a1767b8b1bbe998f0e6e630dcce3783@o157871.ingest.us.sentry.io/4511585502887936'
  config.breadcrumbs_logger = [:active_support_logger, :http_logger]

  # Add data like request headers and IP for users,
  # see https://docs.sentry.io/platforms/ruby/data-management/data-collected/ for more info
  config.send_default_pii = true

  # Dokku builds from an archive without .git, so Sentry cannot detect the
  # release itself, and sessions without a release are dropped. Dokku exposes
  # the deployed commit as GIT_REV.
  config.release = ENV['SENTRY_RELEASE'].presence || ENV['GIT_REV'].presence || config.release

  # Release health sessions (Crash Free Sessions). On by default, kept explicit.
  config.auto_session_tracking = true

  # Traffic is low, so trace every request.
  config.traces_sample_rate = 1.0
end
