class AgentNotify < Formula
  desc "Cross-platform notifications for AI coding agents (Codex, Claude Code, Gemini CLI)"
  homepage "https://github.com/paultendo/agent-notify"
  url "https://github.com/paultendo/agent-notify/archive/refs/tags/v1.3.0.tar.gz"
  sha256 "283311f49cfa464b2fdb681b6faf778c0be08403d36ee5fdb14603059fcdf7e1"
  license "AGPL-3.0-only"

  def install
    bin.install "agent-notify"
  end

  test do
    assert_match "agent-notify", shell_output("#{bin}/agent-notify --version")
  end
end
