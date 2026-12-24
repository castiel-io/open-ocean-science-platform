import { analyze } from "./argo.mjs";

let grid;
async function dispatch(data) {
  if (data && Object.hasOwn(data, "surface")) {
    return [(await import("./surface.mjs")).surface(data.surface)];
  }
  if (data && Object.hasOwn(data, "series")) {
    return (await import("./environment.mjs")).analyzeSeries(data);
  }
  if (data && Object.hasOwn(data, "terrain")) {
    return (await import("./environment.mjs")).checkTerrain(data.terrain);
  }
  if (data && Object.hasOwn(data, "grid")) {
    switch (data.grid) {
      case "build": {
        const { buildGrid } = await import("./catalog.mjs");
        grid = await buildGrid(data.index);
        const { total, unlocated, counts } = grid;
        return [{kind: "grid", total, unlocated, counts}];
      }
      case "query":
        if (!grid) throw new Error("Build a grid first.");
        return grid.query(data.options);
      case "clear":
        grid = undefined;
        return [];
      default:
        throw new Error("Unknown grid operation.");
    }
  }
  if (data && Object.hasOwn(data, "index")) return (await import("./catalog.mjs")).search(data);
  return analyze(data);
}

// Process one batch at a time and let a later request recover after an error.
let queue = Promise.resolve();
self.onmessage = ({data}) => {
  const id = data?.id;
  queue = queue.then(async () => {
    try {
      const rows = await dispatch(data);
      self.postMessage({id, ok: true, rows});
    } catch (error) {
      self.postMessage({id, ok: false, error: error.message || "Invalid input."});
    }
  });
};
