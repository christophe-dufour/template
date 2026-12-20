// Greets name, or the world when it is empty.
export function greeting(name = ""): string {
  return `Hello, ${name || "world"}!`;
}
