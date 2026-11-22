defmodule Calendex.Auth.MagicLinkJobTest do
  use Calendex.DataCase, async: true
  use Oban.Testing, repo: Calendex.Repo

  import Swoosh.TestAssertions

  alias Calendex.Auth.LoginToken
  alias Calendex.Auth.MagicLinkJob

  defp run(email), do: perform_job(MagicLinkJob, %{"email" => email})

  # The one /login/:token link in the mail just sent.
  defp mailed_link do
    assert_received {:email, %Swoosh.Email{text_body: body}}
    [link] = Regex.run(~r{http://\S+/login/[A-Za-z0-9_-]+}, body)
    link
  end

  test "runs on its own queue (phoenix C4)" do
    assert MagicLinkJob.new(%{"email" => "x"}).changes.queue == "auth_magic_link"
  end

  test "mails the owner a link (auth:V1)" do
    assert run("owner@example.com") == :ok
    assert_email_sent(to: [{"", "owner@example.com"}])
  end

  test "matches the owner address trimmed and case-insensitive" do
    run("  Owner@Example.COM ")
    assert_email_sent(to: [{"", "owner@example.com"}])
  end

  test "mails no one and issues nothing for another address (.:V9)" do
    assert run("stranger@example.com") == :ok
    assert_no_email_sent()
    refute Repo.exists?(LoginToken)
  end

  test "mails no one for an empty address" do
    run("")
    assert_no_email_sent()
  end

  test "links to this server from config, never the request Host" do
    run("owner@example.com")
    link = mailed_link()
    assert String.starts_with?(link, CalendexWeb.Endpoint.url() <> "/login/")
    assert link =~ ~r{^http://localhost:\d+/login/}
  end

  test "mails a link whose token redeems (auth:V1)" do
    run("owner@example.com")
    [_base, token] = String.split(mailed_link(), "/login/")
    assert LoginToken.redeem(token)
  end

  test "keeps the raw token out of the job args" do
    job = MagicLinkJob.new(%{"email" => "owner@example.com"})
    assert job.changes.args == %{"email" => "owner@example.com"}
  end
end
