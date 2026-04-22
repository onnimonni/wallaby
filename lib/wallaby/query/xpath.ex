defmodule Wallaby.Query.XPath do
  @moduledoc false
  # credo:disable-for-this-file Credo.Check.Readability.MaxLineLength

  @type query :: String.t()
  @type xpath :: String.t()
  @type name :: query
  @type id :: query
  @type label :: query

  @doc """
  XPath for links

  This xpath is gracious ripped from capybara via
  https://github.com/jnicklas/xpath/blob/master/lib/xpath/html.rb
  """
  def link(lnk) do
    s = xpath_string(lnk)

    ~s{.//a[./@href][(((./@id = #{s} or contains(normalize-space(string(.)), #{s})) or contains(./@title, #{s})) or .//img[contains(./@alt, #{s})])]}
  end

  @doc """
  Match any clickable buttons
  """
  def button(query) do
    types = "./@type = 'submit' or ./@type = 'reset' or ./@type = 'button' or ./@type = 'image'"
    s = xpath_string(query)

    locator =
      ~s{(((./@id = #{s} or ./@name = #{s} or ./@value = #{s} or ./@alt = #{s} or ./@title = #{s} or contains(normalize-space(string(.)), #{s}))))}

    ~s{.//input[#{types}][#{locator}] | .//button[(not(./@type) or #{types})][#{locator}]}
  end

  @doc """
  Match any radio buttons
  """
  def radio_button(query) do
    s = xpath_string(query)

    ~s{.//input[./@type = 'radio'][(((./@id = #{s} or ./@name = #{s}) or ./@placeholder = #{s}) or ./@id = //label[contains(normalize-space(string(.)), #{s})]/@for)] | .//label[contains(normalize-space(string(.)), #{s})]//.//input[./@type = "radio"]}
  end

  @doc """
  Match any `input` or `textarea` that can be filled with text.
  Excludes any inputs with types of `submit`, `image`, `radio`, `checkbox`,
  `hidden`, or `file`.
  """
  def fillable_field(query) when is_binary(query) do
    s = xpath_string(query)

    ~s{.//*[self::input | self::textarea][not(./@type = 'submit' or ./@type = 'image' or ./@type = 'radio' or ./@type = 'checkbox' or ./@type = 'hidden' or ./@type = 'file')][(((./@id = #{s} or ./@name = #{s}) or ./@placeholder = #{s}) or ./@id = //label[contains(normalize-space(string(.)), #{s})]/@for)] | .//label[contains(normalize-space(string(.)), #{s})]//.//*[self::input | self::textarea][not(./@type = 'submit' or ./@type = 'image' or ./@type = 'radio' or ./@type = 'checkbox' or ./@type = 'hidden' or ./@type = 'file')]}
  end

  @doc """
  Match any checkboxes
  """
  def checkbox(query) do
    s = xpath_string(query)

    ~s{.//input[./@type = 'checkbox'][(((./@id = #{s} or ./@name = #{s}) or ./@placeholder = #{s}) or ./@id = //label[contains(normalize-space(string(.)), #{s})]/@for)] | .//label[contains(normalize-space(string(.)), #{s})]//.//input[./@type = "checkbox"]}
  end

  @doc """
  Match any `select` by name, id, or label.
  """
  def select(query) do
    s = xpath_string(query)

    ~s{.//select[(((./@id = #{s} or ./@name = #{s})) or ./@name = //label[contains(normalize-space(string(.)), #{s})]/@for or ./@id = //label[contains(normalize-space(string(.)), #{s})]/@for)] | .//label[contains(normalize-space(string(.)), #{s})]//.//select}
  end

  @doc """
  Match any `option` by visible text
  """
  def option(query) do
    s = xpath_string(query)
    ~s{.//option[normalize-space(text())=#{s}]}
  end

  @doc """
  Matches any file field by name, id, or label
  """
  def file_field(query) do
    s = xpath_string(query)

    ~s{.//input[./@type = 'file'][(((./@id = #{s} or ./@name = #{s})) or ./@id = //label[contains(normalize-space(string(.)), #{s})]/@for)] | .//label[contains(normalize-space(string(.)), #{s})]//.//input[./@type = 'file']}
  end

  @doc """
  Matches any element by its inner text.
  """
  def text(selector) do
    s = xpath_string(selector)
    ~s{.//*[contains(normalize-space(text()), #{s})]}
  end

  @doc """
  Matches any element by its attribute name and value pair.
  """
  def attribute(name, value) do
    ~s{.//*[./@#{name} = #{xpath_string(value)}]}
  end

  # XPath 1.0 has no escape sequences for string literals. The workaround:
  # - no double quotes → wrap in double quotes (common case, same output as before)
  # - no single quotes → wrap in single quotes
  # - both quote types → use concat() to compose fragments
  defp xpath_string(value) do
    cond do
      not String.contains?(value, "\"") ->
        ~s("#{value}")

      not String.contains?(value, "'") ->
        "'#{value}'"

      true ->
        parts =
          value
          |> String.split("\"")
          |> Enum.map_join(~s(, '"', ), fn part -> ~s("#{part}") end)

        "concat(#{parts})"
    end
  end
end
