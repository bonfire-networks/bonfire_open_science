# SPDX-License-Identifier: AGPL-3.0-only
defmodule Bonfire.OpenScience.ProviderTokenLinkTest do
  @moduledoc """
  ORCID and Zenodo act for the user after sign-in (write works to ORCID, publish deposits to Zenodo), using the token saved when the user linked the account. Linking through the SSO callback path must keep that token, and so must the scrub of tokens from other links. A provider used only to sign in keeps no token.
  """
  use Bonfire.OpenScience.DataCase, async: false
  @moduletag :backend

  import Tesla.Mock
  import Bonfire.Common.Config, only: [repo: 0]

  alias Bonfire.OpenID.Client
  alias Bonfire.Files.Media
  alias Bonfire.OpenScience.ORCID
  alias Bonfire.OpenScience.Zenodo
  alias Bonfire.Social.Graph.Aliases

  @token_keys ~w(access_token refresh_token id_token token_type expires_in scope)

  # shaped like `Client.provider_config/1` returns them, without any flag set
  @orcid_config %{display_name: "ORCID"}
  @zenodo_config %{display_name: "Zenodo", authorize_uri: "https://zenodo.org/oauth/authorize"}
  @github_config %{display_name: "GitHub"}

  setup do
    previous_env =
      for var <- ["INVENIO_RDM_PERSONAL_TOKEN", "ORCID_WITH_MEMBER_API"],
          do: {var, System.get_env(var)}

    # the instance token would mask a missing user token
    System.delete_env("INVENIO_RDM_PERSONAL_TOKEN")
    System.put_env("ORCID_WITH_MEMBER_API", "yes")

    on_exit(fn ->
      for {var, value} <- previous_env do
        if value, do: System.put_env(var, value), else: System.delete_env(var)
      end
    end)

    # linking ORCID fetches the record and works, with the saved token
    test_pid = self()

    mock(fn %{method: :get, url: "https://pub.orcid.org/" <> _ = url, headers: headers} ->
      send(test_pid, {:orcid_get, url, List.keyfind(headers, "Authorization", 0)})

      %Tesla.Env{
        status: 200,
        headers: [{"content-type", "application/json"}],
        body: Jason.encode!(%{"person" => %{"name" => %{"given-names" => %{"value" => "Jo"}}}})
      }
    end)

    :ok
  end

  defp tokens(prefix) do
    %{
      "access_token" => "#{prefix}-access",
      "refresh_token" => "#{prefix}-refresh",
      "id_token" => "#{prefix}-id",
      "token_type" => "bearer",
      "expires_in" => 3600,
      "scope" => "openid"
    }
  end

  defp orcid_params(orcid) do
    %{"iss" => "https://orcid.org", "sub" => orcid, "name" => "Josiah Carberry"}
  end

  defp random_orcid, do: "0000-0002-1825-#{Enum.random(1000..9999)}"

  defp link_zenodo!(user) do
    assert {:ok, _} =
             Client.link_provider_alias(
               user,
               :zenodo,
               @zenodo_config,
               Map.merge(tokens("zen"), %{"id" => "#{Enum.random(100_000..999_999)}"})
             )
  end

  defp link_orcid!(user, orcid) do
    assert {:ok, _} =
             Client.link_provider_alias(
               user,
               :orcid,
               @orcid_config,
               Map.merge(tokens("orc"), orcid_params(orcid))
             )
  end

  test "Zenodo publishes with the token saved when the user linked Zenodo" do
    user = fake_user!()
    link_zenodo!(user)

    assert {:ok, "zen-access", :zenodo} = Zenodo.get_user_zenodo_token(user)
  end

  test "ORCID writes with the token saved when the user linked ORCID" do
    user = fake_user!()
    link_orcid!(user, random_orcid())

    assert {:ok, "orc-access"} = ORCID.get_user_orcid_write_token(user)
  end

  test "refreshing the ORCID record sends the token saved when the user linked ORCID" do
    user = fake_user!()
    orcid = random_orcid()
    link_orcid!(user, orcid)

    media = ORCID.user_orcid_meta(user)

    assert [%Media{} = refreshed] = ORCID.fetch_orcid_record(user, media)
    assert refreshed.metadata["orcid"]["person"]

    assert_received {:orcid_get, "https://pub.orcid.org/v3.0/" <> _,
                     {"Authorization", "Bearer orc-access"}}
  end

  test "refreshing an ORCID record saved without a token returns nothing" do
    user = fake_user!()
    orcid = random_orcid()

    {:ok, _} =
      Aliases.add(
        user,
        {:provider, :orcid, "ORCID", "https://orcid.org/#{orcid}", orcid_params(orcid)},
        update_existing: true
      )

    assert [] = ORCID.fetch_orcid_record(user, ORCID.user_orcid_meta(user))
  end

  test "scrubbing tokens keeps the ORCID and Zenodo tokens and removes the others" do
    orcid_user = fake_user!()
    zenodo_user = fake_user!()
    github_user = fake_user!()
    orcid = random_orcid()
    github_url = "https://github.com/scrub-#{Enum.random(100_000..999_999)}"

    # links saved with their tokens, as before tokens were dropped on link
    for {user, provider, name, url, params} <- [
          {orcid_user, :orcid, "ORCID", "https://orcid.org/#{orcid}",
           Map.merge(tokens("orc"), orcid_params(orcid))},
          {zenodo_user, :zenodo, "Zenodo",
           "https://zenodo.org#user_id=#{Enum.random(100_000..999_999)}", tokens("zen")},
          {github_user, :github, "GitHub", github_url,
           Map.merge(tokens("gh"), %{"html_url" => github_url})}
        ] do
      {:ok, _} =
        Aliases.add(user, {:provider, provider, name, url, params}, update_existing: true)
    end

    # the saved tokens are there before the scrub
    assert {:ok, "orc-access"} = ORCID.get_user_orcid_write_token(orcid_user)
    assert {:ok, "zen-access", :zenodo} = Zenodo.get_user_zenodo_token(zenodo_user)

    Client.scrub_stored_provider_tokens(repo())

    assert {:ok, "orc-access"} = ORCID.get_user_orcid_write_token(orcid_user)
    assert {:ok, "zen-access", :zenodo} = Zenodo.get_user_zenodo_token(zenodo_user)

    {:ok, github} = Media.get_by_path(github_url)
    refute Enum.any?(@token_keys, &Map.has_key?(github.metadata["github"], &1))
  end

  test "a provider used only to sign in keeps no token on the link (control)" do
    user = fake_user!()
    url = "https://github.com/signin-#{Enum.random(100_000..999_999)}"

    assert {:ok, _} =
             Client.link_provider_alias(
               user,
               :github,
               @github_config,
               Map.merge(tokens("gh"), %{"html_url" => url, "login" => "signin"})
             )

    {:ok, media} = Media.get_by_path(url)
    stored = media.metadata["github"]

    assert stored["login"] == "signin"
    refute Enum.any?(@token_keys, &Map.has_key?(stored, &1))
  end
end
