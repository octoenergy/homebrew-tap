require "net/http"
require "uri"

class CustomCurlDownloadStrategy < CurlDownloadStrategy
  ZSCALER_CHECK_URL = URI("https://ismyzscalerconnected.ktl.net").freeze

  def fetch(timeout: nil)
    return super if ENV["HOMEBREW_CIRCLECI"]

    zscaler_ok =
      begin
        uri = ZSCALER_CHECK_URL
        Net::HTTP.start(
          uri.hostname,
          uri.port,
          use_ssl:      true,
          open_timeout: 2,
          read_timeout: 2,
        ) { |http| http.get(uri.request_uri).body.strip.downcase }
      rescue
        ""
      end
    raise <<~EOS unless zscaler_ok.to_s.include?("yes")
      Zscaler does not appear to be connected.

      Please connect to Zscaler Private Access and try again.

      Check your status at: #{ZSCALER_CHECK_URL}
    EOS

    super
  end

  def curl_args(...)
    args = super
    cert_path = ENV.fetch("HOMEBREW_SSL_CLIENT_CERT", "")
    if !cert_path.empty? && File.exist?(File.expand_path(cert_path))
      args += ["--key", File.expand_path(cert_path), "--cert", File.expand_path(cert_path)]
    end
    args
  end
end

class Ktt < Formula
  include Language::Python::Virtualenv

  desc "Fast, dependency-aware local test runner for kraken-core"
  homepage "https://github.com/octoenergy/ktt/"
  url "https://nexus.ktl.net/repository/pypi-kraken-private/packages/ktt/0.2.0/ktt-0.2.0.tar.gz",
      using: CustomCurlDownloadStrategy
  sha256 "e655d667589e21afb50b726a79cb602e888b1b9df16d9b96cb83155304642e68"
  head "https://github.com/octoenergy/ktt.git", branch: "main"

  livecheck do
    url "https://nexus.ktl.net/service/rest/v1/search?repository=pypi-kraken-private&name=ktt"
    strategy :nexus_json
  end

  depends_on "postgresql@18"
  depends_on "python@3.13"
  depends_on "uv"

  def install
    venv = virtualenv_create(libexec)

    ENV["UV_PROJECT_ENVIRONMENT"] = venv.root.to_s
    ENV["VIRTUAL_ENV"] = venv.root.to_s

    if ENV["HOMEBREW_CIRCLECI"]
      # Set required UV env vars for mutual auth to Nexus
      # These are set in the CircleCI config
      ENV["UV_DEFAULT_INDEX"] = ENV.fetch("HOMEBREW_UV_DEFAULT_INDEX", nil)
      ENV["NETRC"] = ENV.fetch("HOMEBREW_UV_NETRC", nil)
      ENV["UV_SYSTEM_CERTS"] = ENV.fetch("HOMEBREW_UV_SYSTEM_CERTS", nil)
      ENV["SSL_CLIENT_CERT"] = ENV.fetch("HOMEBREW_SSL_CLIENT_CERT", nil)
    end

    # Install deps + package into venv
    uv = formula_opt_bin("uv") / "uv"
    cd buildpath do
      system uv, "sync", "--no-dev", "--no-editable"
    end

    bin.install_symlink(venv.root / "bin/ktt")
  end

  def caveats
    <<~EOS
      To set up ktt for your kraken-core checkout:
        cd /path/to/kraken-core
        ktt init

      To teach AI coding agents (OpenCode, Claude Code, Codex, Cursor) to use ktt:
        ktt agent-setup
    EOS
  end

  test do
    assert_match "ktt ", shell_output("#{bin}/ktt --version")
  end
end
