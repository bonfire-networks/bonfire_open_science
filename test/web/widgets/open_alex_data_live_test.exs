# SPDX-License-Identifier: AGPL-3.0-only
defmodule Bonfire.OpenScience.OpenAlex.DataLiveTest do
  @moduledoc """
  The OpenAlex widget shows the topics of the author whose ORCID a user linked, as returned (and cached) by `Publications.get_author_info/1`.
  """
  use Bonfire.OpenScience.DataCase, async: false
  @moduletag :backend

  import Phoenix.LiveViewTest
  import Tesla.Mock

  alias Bonfire.Files.Media

  @endpoint Application.compile_env!(:bonfire, :endpoint_module)

  setup do
    orcid_id = "0000-0002-1825-#{Enum.random(1000..9999)}"

    mock(fn
      %{method: :get, url: "https://api.openalex.org/authors/" <> _} ->
        %Tesla.Env{
          status: 200,
          headers: [{"content-type", "application/json"}],
          body:
            Jason.encode!(%{
              "works_count" => 3,
              "topics" => [%{"display_name" => "Quantum Gardening", "count" => 7}]
            })
        }

      %{method: :get, url: "https://api.openalex.org/works" <> _} ->
        %Tesla.Env{
          status: 200,
          headers: [{"content-type", "application/json"}],
          body: Jason.encode!(%{"group_by" => [%{"key_display_name" => "article", "count" => 4}]})
        }
    end)

    user = fake_user!()
    url = "https://orcid.org/#{orcid_id}"

    {:ok, media} =
      Media.insert(user, url, %{media_type: "orcid", size: 0}, %{url: url, path: url})

    {:ok, _} = Bonfire.Social.Graph.Aliases.add(user, media)

    {:ok, user: user}
  end

  test "widget loads the author topics", %{user: user} do
    html =
      render_component(Bonfire.OpenScience.OpenAlex.DataLive,
        id: "open-alex-data",
        user: user
      )

    assert html =~ "Quantum Gardening"
  end

  test "widget shows the works by type with their counts", %{user: user} do
    html =
      render_component(Bonfire.OpenScience.OpenAlex.DataLive,
        id: "open-alex-data",
        user: user
      )

    assert html =~ ~r/Article.*?>\s*4\s*</s
  end
end
