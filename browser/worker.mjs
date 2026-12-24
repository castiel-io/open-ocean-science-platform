import { analyze } from "./argo.mjs";

// Process one batch at a time and let a later request recover after an error.
let queue = Promise.resolve();
self.onmessage = ({data}) => {
  const id = data?.id;
  queue = queue.then(async () => {
    try {
      const rows = await analyze(data);
      self.postMessage({id, ok: true, rows});
    } catch (error) {
      self.postMessage({id, ok: false, error: error.message || "Invalid input."});
    }
  });
};
