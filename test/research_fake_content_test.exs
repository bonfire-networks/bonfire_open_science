# SPDX-License-Identifier: AGPL-3.0-only
defmodule Bonfire.OpenScience.ResearchFakeContentTest do
  @moduledoc """
  The `:research` feed preset's fake content (`Bonfire.Social.Fake.create_test_content/4`) saves the work behind a DOI, which needs this extension.
  """
  use Bonfire.OpenScience.DataCase, async: false
  @moduletag :backend

  import Tesla.Mock

  alias Bonfire.Files.Media

  @title "Beyond Replication: A Mocked Study"

  setup do
    mock(fn
      %{method: :get, url: "https://en.wikipedia.org/" <> _} ->
        %Tesla.Env{status: 404, headers: [], body: ""}

      %{method: :get, url: "https://api.crossref.org/works/" <> _} ->
        %Tesla.Env{
          status: 200,
          headers: [{"content-type", "application/json"}],
          body:
            Jason.encode!(%{
              "message" => %{
                "DOI" => "10.1080/1047840X.2012.720832",
                "title" => [@title],
                "type" => "journal-article",
                "link" => [
                  %{
                    "URL" => "https://www.tandfonline.com/doi/pdf/10.1080/1047840X.2012.720832",
                    "content-type" => "unspecified"
                  }
                ]
              }
            })
        }

      _ ->
        %Tesla.Env{status: 404, headers: [], body: ""}
    end)

    {:ok, user: fake_user!(), other: fake_user!()}
  end

  test "create_test_content/4 for :research returns the media saved from the DOI", %{
    user: user,
    other: other
  } do
    assert {%Media{} = media, _activity} =
             Bonfire.Social.Fake.create_test_content(:research, user, other)

    assert media.metadata["crossref"]["DOI"] == "10.1080/1047840X.2012.720832"
    assert media.metadata["crossref"]["title"] == [@title]
  end
end
