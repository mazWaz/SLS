export type Joint = [x: number, y: number, z: number, confidence: number];

export type JointName =
  | "head" | "neck"
  | "left_shoulder" | "right_shoulder"
  | "left_elbow" | "right_elbow"
  | "left_hand" | "right_hand"
  | "torso"
  | "left_hip" | "right_hip"
  | "left_knee" | "right_knee"
  | "left_foot" | "right_foot";

export interface User {
  id: number;
  state?: number; // 1=CALIBRATING, 2=TRACKED, 3+=CALIBRATION_ERROR_*
  com?: [number, number, number]; // center of mass [px, py, mm-depth]
  joints: Partial<Record<JointName, Joint>>;
}

export const SKELETON_STATE = {
  NONE: 0,
  CALIBRATING: 1,
  TRACKED: 2,
} as const;

export interface KinectFrame {
  t: number;
  width: number;
  height: number;
  users: User[];
  rgb_jpeg_b64?: string;
  depth_jpeg_b64?: string;
  ir_jpeg_b64?: string;
}

export const SKELETON_BONES: [JointName, JointName][] = [
  ["head", "neck"],
  ["neck", "left_shoulder"], ["neck", "right_shoulder"],
  ["left_shoulder", "left_elbow"], ["left_elbow", "left_hand"],
  ["right_shoulder", "right_elbow"], ["right_elbow", "right_hand"],
  ["neck", "torso"],
  ["torso", "left_hip"], ["torso", "right_hip"],
  ["left_hip", "left_knee"], ["left_knee", "left_foot"],
  ["right_hip", "right_knee"], ["right_knee", "right_foot"],
];
