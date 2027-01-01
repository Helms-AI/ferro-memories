/** What the page tells the scene. */
export interface SceneState {
  /** Strength of the sample memory, from 0 to 1. */
  weight: number;
  /** The trust ring in focus, or null. */
  ring: number | null;
}

export const sceneState: SceneState = { weight: 0.78, ring: null };
