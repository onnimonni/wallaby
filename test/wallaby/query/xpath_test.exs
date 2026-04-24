defmodule Wallaby.XPathTest do
  use ExUnit.Case

  alias Wallaby.Query.XPath

  describe "xpath_string quoting (via public functions)" do
    test "plain string uses double-quote wrapping" do
      assert XPath.option("foo") == ~s{.//option[normalize-space(text())="foo"]}
    end

    test "string with single quote uses double-quote wrapping" do
      assert XPath.option("it's") == ~s{.//option[normalize-space(text())="it's"]}
    end

    test "string with double quote uses single-quote wrapping" do
      assert XPath.option(~s{say "hi"}) == ~s{.//option[normalize-space(text())='say "hi"']}
    end

    test "string with both quote types uses concat()" do
      result = XPath.option(~s{it's "fun"})
      assert String.starts_with?(result, ~s{.//option[normalize-space(text())=concat(})
      assert String.contains?(result, "it's")
      assert String.contains?(result, ~s{"fun"})
    end

    test "link with double quote produces valid xpath" do
      result = XPath.link(~s{my "link"})
      assert String.contains?(result, ~s{'my "link"'})
    end

    test "button with double quote produces valid xpath" do
      result = XPath.button(~s{say "ok"})
      assert String.contains?(result, ~s{'say "ok"'})
    end
  end
end
