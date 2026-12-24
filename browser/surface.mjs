import { surfaceJSON } from "../_build/js/release/build/browser/engine/engine.js";

export function surface(request) {
  const text = JSON.stringify(request, (_, value) => {
    if (value === undefined || (typeof value === "number" && !Number.isFinite(value))) {
      throw new TypeError("Use finite coordinates and null for missing elevations.");
    }
    return value;
  });
  const result = text && surfaceJSON(text);
  if (!result) throw new Error("Invalid surface request.");
  return JSON.parse(result);
}
