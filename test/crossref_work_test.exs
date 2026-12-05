# SPDX-License-Identifier: AGPL-3.0-only
defmodule Bonfire.OpenScience.CrossrefWorkTest do
  @moduledoc """
  Sharing a DOI saves the work's metadata from Crossref, whether or not Crossref lists links for it.
  """
  use Bonfire.OpenScience.DataCase, async: false
  @moduletag :backend

  import Tesla.Mock

  alias Bonfire.Files.Media

  @title "Beyond Replication: A Mocked Study"

  defp mock_crossref(extra) do
    mock(fn
      %{method: :get, url: "https://en.wikipedia.org/" <> _} ->
        %Tesla.Env{status: 404, headers: [], body: ""}

      %{method: :get, url: "https://api.crossref.org/works/" <> _} ->
        %Tesla.Env{
          status: 200,
          headers: [{"content-type", "application/json"}],
          body:
            Jason.encode!(%{
              "message" =>
                Map.merge(
                  %{
                    "DOI" => "10.1080/1047840X.2012.720832",
                    "title" => [@title],
                    "type" => "journal-article"
                  },
                  extra
                )
            })
        }

      _ ->
        %Tesla.Env{status: 404, headers: [], body: ""}
    end)
  end

  defp save_work(user) do
    url = "https://doi.org/10.1080/1047840X.2012.720832"
    Bonfire.OpenScience.maybe_fetch_and_save_work(user, url)
    Media.get_by_url(url)
  end

  # the positive first: a record with links (none of them a PDF) is saved
  test "a work whose Crossref record lists links is saved with its title" do
    mock_crossref(%{
      "link" => [%{"URL" => "https://example.com/landing", "content-type" => "unspecified"}]
    })

    assert {:ok, %Media{} = media} = save_work(fake_user!())
    assert media.metadata["crossref"]["title"] == [@title]
  end

  test "a work whose Crossref record lists no links is saved with its title" do
    mock_crossref(%{})

    assert {:ok, %Media{} = media} = save_work(fake_user!())
    assert media.metadata["crossref"]["title"] == [@title]
  end
end
