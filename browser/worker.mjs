import { analyze, openAtlas } from "./argo.mjs";

let grid, cache, profiles;
async function dispatch(data) {
  if (data && Object.hasOwn(data, "atlasSession")) {
    switch (data.atlasSession) {
      case "open": {
        const next = await openAtlas(data.atlas);
        profiles?.close();
        profiles = next;
        return [{kind: "atlas_session", open: true}];
      }
      case "analyze":
        if (!profiles) throw new Error("Open an atlas session first.");
        return profiles.analyze(data);
      case "clear":
        profiles?.close();
        profiles = undefined;
        return [];
      default:
        throw new Error("Unknown atlas session operation.");
    }
  }
  if (data && Object.hasOwn(data, "replay")) {
    return (await import("./workflow.mjs")).replayStudy(data.replay);
  }
  if (data && Object.hasOwn(data, "study")) {
    return (await import("./study.mjs")).study(data.study);
  }
  if (data && Object.hasOwn(data, "hydro")) {
    return (await import("./hydro.mjs")).analyzeHydro(data.hydro);
  }
  if (data && Object.hasOwn(data, "surface")) {
    return [(await import("./surface.mjs")).surface(data.surface)];
  }
  if (data && Object.hasOwn(data, "series")) {
    return (await import("./environment.mjs")).analyzeSeries(data);
  }
  if (data && Object.hasOwn(data, "terrain")) {
    return (await import("./environment.mjs")).checkTerrain(data.terrain);
  }
  if (data && Object.hasOwn(data, "cache")) {
    switch (data.cache) {
      case "build": {
        const { buildCache } = await import("./cache.mjs");
        return [{kind: "cache", file: await buildCache(data.index)}];
      }
      case "open": {
        const { openCache } = await import("./cache.mjs");
        cache = await openCache(data.file);
        return [{kind: "cache", total: cache.total, blocks: cache.blocks}];
      }
      case "update": {
        if (!cache) throw new Error("Open a catalog cache first.");
        const result = await cache.update(data.changes);
        const { openCache } = await import("./cache.mjs");
        cache = await openCache(result.file);
        return [{kind: "cache", total: cache.total, blocks: cache.blocks, ...result}];
      }
      case "query":
        if (!cache) throw new Error("Open a catalog cache first.");
        return cache.query(data.options);
      case "clear":
        cache = undefined;
        return [];
      default:
        throw new Error("Unknown cache operation.");
    }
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
