import { expect, test } from "bun:test";
import { greeting } from "./greeting";

test("greets the name given, or the world", () => {
  expect(greeting()).toBe("Hello, world!");
  expect(greeting("Ada")).toBe("Hello, Ada!");
});
