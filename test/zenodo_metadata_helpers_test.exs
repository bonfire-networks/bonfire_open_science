# SPDX-License-Identifier: AGPL-3.0-only
defmodule Bonfire.OpenScience.Zenodo.MetadataHelpersTest do
  use ExUnit.Case, async: true
  @moduletag :backend

  alias Bonfire.OpenScience.Zenodo.MetadataHelpers

  test "a non-empty subject is kept under \"subjects\"" do
    subject = %{"term" => "Open science", "identifier" => "https://example.com/open-science"}

    assert %{"subjects" => [^subject]} =
             MetadataHelpers.clean_metadata_for_zenodo(%{"subjects" => [subject]})
  end

  test "an empty subject map is dropped, and so is \"subjects\" when nothing is left" do
    refute Map.has_key?(
             MetadataHelpers.clean_metadata_for_zenodo(%{"subjects" => [%{}]}),
             "subjects"
           )
  end

  test "an empty subject is dropped while a non-empty one stays" do
    subject = %{"term" => "Open science"}

    assert %{"subjects" => [^subject]} =
             MetadataHelpers.clean_metadata_for_zenodo(%{"subjects" => [%{}, subject]})
  end
end
