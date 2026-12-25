#version 300 es

precision highp float;
precision highp int;

uniform uint naga_vs_first_instance;

struct Pane {
    vec4 at;
    int card;
};
struct Rough {
    vec4 pool;
    vec4 light;
    vec4 shine;
    vec4 air;
};
const float FINE = 200.0;
const float ROOM = 0.24;
const float LESS = 4.0;
const float APART[6] = float[6](-0.2, 0.32, -0.36, 0.1, 0.38, -0.15);
const vec3 GAS = vec3(0.16, 1.0, 0.1);
const bool STREET_HERE = true;
const bool FILM_HERE = true;
const bool BULBS_HERE = true;
const bool CRASH_HERE = true;
const int BARE = 0;
const vec3 DARK = vec3(0.0353, 0.0275, 0.0314);
const vec3 RED = vec3(0.8471, 0.0627, 0.1686);
const vec3 SHINE = vec3(1.0, 0.8314, 0.4784);

flat out int _vs2fs_location0;

float hash12_(vec2 p) {
    uvec2 v = uvec2(0u);
    v = ((uvec2((ivec2(floor(p)) + ivec2(32768))) * 1664525u) + uvec2(1013904223u));
    uint _e14 = v.x;
    uint _e16 = v.y;
    v.x = (_e14 + (_e16 * 1664525u));
    uint _e21 = v.y;
    uint _e23 = v.x;
    v.y = (_e21 + (_e23 * 1664525u));
    uvec2 _e27 = v;
    uvec2 _e28 = v;
    v = (_e27 ^ (_e28 >> uvec2(16u)));
    uint _e34 = v.x;
    uint _e36 = v.y;
    v.x = (_e34 + (_e36 * 1664525u));
    uint _e41 = v.y;
    uint _e43 = v.x;
    v.y = (_e41 + (_e43 * 1664525u));
    uvec2 _e47 = v;
    uvec2 _e48 = v;
    v = (_e47 ^ (_e48 >> uvec2(16u)));
    uint _e54 = v.x;
    return (float((_e54 >> 8u)) / 16777216.0);
}

float vnoise(vec2 p_1) {
    vec2 i_30 = floor(p_1);
    vec2 f_3 = (p_1 - i_30);
    vec2 w_1 = (((f_3 * f_3) * f_3) * ((f_3 * ((f_3 * 6.0) - vec2(15.0))) + vec2(10.0)));
    float _e15 = hash12_(i_30);
    float _e20 = hash12_((i_30 + vec2(1.0, 0.0)));
    float _e27 = hash12_((i_30 + vec2(0.0, 1.0)));
    float _e32 = hash12_((i_30 + vec2(1.0, 1.0)));
    return mix(mix(_e15, _e20, w_1.x), mix(_e27, _e32, w_1.x), w_1.y);
}

vec3 push(vec2 d, float r4_, vec2 m) {
    vec2 l = (d - vec2(((m.x * d.x) + (m.y * d.y)), ((m.y * d.x) - (m.x * d.y))));
    float n_4 = (1.0 / (dot(d, l) + 0.0005));
    float f_4 = ((r4_ * n_4) * n_4);
    return vec3(f_4, (((-4.0 * f_4) * n_4) * l));
}

vec3 thread(vec2 p_2, vec2 a, vec2 b, vec2 r) {
    vec2 l_1 = (b - a);
    float long_ = max(dot(l_1, l_1), 1e-5);
    float h_1 = clamp((dot((p_2 - a), l_1) / long_), 0.0, 1.0);
    float w_2 = ((2.0 * h_1) - 1.0);
    float waist = ((r.x - r.y) * smoothstep(0.06, 0.3, sqrt(long_)));
    float k_2 = (r.y + (((waist * w_2) * w_2) * (3.0 - (2.0 * abs(w_2)))));
    vec3 _e44 = push(((p_2 - a) - (l_1 * h_1)), (((k_2 * k_2) * k_2) * k_2), vec2(0.0));
    return vec3(_e44.x, (_e44.yz + (l_1 * (((((48.0 * _e44.x) * waist) * w_2) * (1.0 - abs(w_2))) / (max(k_2, 0.0001) * long_)))));
}

float lane(float x, float a_1, float b_1, float s, float one) {
    float e_1 = max(s, one);
    return (smoothstep((a_1 - e_1), (a_1 + e_1), x) * (1.0 - smoothstep((b_1 - e_1), (b_1 + e_1), x)));
}

float room(float a_2, vec2 side, float sure, float low, float top, float one_1) {
    float v_1 = 0.0;
    float turn_1 = (0.5 + ((0.5 * sure) * sin(((atan(side.y, (side.x + 1e-5)) * 2.0) + 0.9))));
    v_1 = top;
    float _e22 = v_1;
    float _e26 = lane(a_2, 0.62, 9.0, 0.24, one_1);
    v_1 = mix(_e22, 0.035, _e26);
    float _e29 = v_1;
    float _e46 = lane(a_2, (0.94 - (0.05 * low)), (1.03 + (0.24 * low)), 0.032, one_1);
    v_1 = (_e29 + (((0.12 + (0.3 * turn_1)) + (1.75 * low)) * _e46));
    float _e49 = v_1;
    float _e57 = lane(a_2, 1.22, 1.5, 0.12, one_1);
    v_1 = (_e49 + ((0.1 + (0.34 * low)) * _e57));
    float _e60 = v_1;
    float _e71 = lane(a_2, 1.6, 1.7, 0.03, one_1);
    v_1 = (_e60 + ((((0.95 * (1.0 - low)) * turn_1) + 0.18) * _e71));
    float _e74 = v_1;
    float _e82 = lane(a_2, 1.98, 2.46, 0.2, one_1);
    v_1 = (_e74 + ((0.16 + (0.22 * turn_1)) * _e82));
    float _e85 = v_1;
    float _e94 = lane(a_2, 2.62, 2.72, 0.03, one_1);
    v_1 = (_e85 + ((0.24 + ((0.46 * turn_1) * turn_1)) * _e94));
    float _e97 = v_1;
    return _e97;
}

float join(float a_3, float b_2, float k) {
    float h_2 = (max((k - abs((a_3 - b_2))), 0.0) / k);
    return (min(a_3, b_2) - (((h_2 * h_2) * k) * 0.25));
}

float fall(float far, float half_way) {
    float k_3 = (far / half_way);
    return (1.0 / (1.0 + (k_3 * k_3)));
}

float drop(float far_1, float half_way_1) {
    float k_4 = (far_1 / half_way_1);
    return (1.0 / (1.0 + ((k_4 * k_4) * (0.45 + (0.55 * k_4)))));
}

float between_flaps(vec2 q_1) {
    float near_2 = (14.5 + ((max((q_1.x + 5.22), 0.0) * 0.29) / 0.8256));
    float far_3 = (14.5 + ((max((q_1.x - 5.22), 0.0) * 0.29) / 1.0344));
    float soft_2 = (0.6 + (0.045 * max(q_1.x, 0.0)));
    return (1.0 - smoothstep((min(far_3, (near_2 - 1.2)) - soft_2), (near_2 + soft_2), abs(q_1.y)));
}

vec3 sodium(float much) {
    return (vec3(1.0) - exp((-(much) * vec3(3.0, 1.1, 0.09))));
}

float rises(float in_, float round_) {
    float k_5 = (1.0 - clamp((in_ / round_), 0.0, 1.0));
    return sqrt((1.0 - (k_5 * k_5)));
}

vec2 towards(vec2 p_19, vec4 a_5) {
    vec2 to_1 = ((a_5.xy - p_19) / vec2((64.0 * a_5.w)));
    return (to_1 * min(1.0, (3.0 / max(length(to_1), 0.01))));
}

float hides(float d_3, float r_2, float soft_1) {
    return ((smoothstep(soft_1, -(min(r_2, soft_1)), d_3) * r_2) / (r_2 + (0.4 * soft_1)));
}

float in_bowl(vec2 q_2) {
    return max((length((q_2 * vec2(1.0, 1.25))) - 11.0), (-1.5 - q_2.y));
}

float arc(vec2 p_26, vec2 a_7, vec2 b_3, float seed) {
    vec2 l_2 = (b_3 - a_7);
    float long_1 = max(length(l_2), 1.0);
    vec2 way = (l_2 / vec2(long_1));
    float along_2 = (dot((p_26 - a_7), way) / long_1);
    float t = clamp(along_2, 0.0, 1.0);
    float _e21 = vnoise(vec2((t * 6.0), (seed * 13.7)));
    float _e33 = vnoise(vec2((t * 19.0), ((seed * 7.1) + 40.0)));
    float bend = (((((_e21 - 0.5) * 0.42) + ((_e33 - 0.5) * 0.2)) * long_1) * sqrt(max(((4.0 * t) * (1.0 - t)), 0.0)));
    float off_3 = (dot((p_26 - a_7), vec2(-(way.y), way.x)) - bend);
    return length(vec2((off_3 * 0.72), ((along_2 - t) * long_1)));
}

vec3 ember(float heat, float along, float d_4, float half_) {
    float thin = ((0.38 + (0.42 * heat)) * (1.0 - (0.8 * along)));
    vec3 hot = vec3(1.0, (0.16 + (0.8 * smoothstep(0.05, 0.7, heat))), (0.02 + (0.86 * smoothstep(0.4, 0.95, heat))));
    return (((hot * smoothstep(0.0, 0.18, heat)) * (1.0 - (along * along))) * ((1.7 * clamp((0.5 + ((thin - d_4) / (2.0 * half_))), 0.0, 1.0)) + ((0.1 * heat) * exp((-(d_4) / 1.6)))));
}

float rod(vec2 p_34, vec2 a_8, vec2 b_6, float ra, float rb) {
    vec2 l_3 = (b_6 - a_8);
    float h_3 = clamp((dot((p_34 - a_8), l_3) / dot(l_3, l_3)), 0.0, 1.0);
    return (length(((p_34 - a_8) - (l_3 * h_3))) - mix(ra, rb, h_3));
}

float slab(vec2 p_35, vec2 half_1, float r_3) {
    vec2 q_3 = ((abs(p_35) - half_1) + vec2(r_3));
    return ((length(max(q_3, vec2(0.0))) + min(max(q_3.x, q_3.y), 0.0)) - r_3);
}

float off_side(vec2 p_36, vec2 a_9, vec2 b_7, float turn) {
    vec2 l_4 = (b_7 - a_9);
    vec2 v_4 = (p_36 - a_9);
    return ((((l_4.y * v_4.x) - (l_4.x * v_4.y)) * turn) / max(length(l_4), 0.001));
}

float four(vec2 p_37, vec2 a_10, vec2 b_8, vec2 c_3, vec2 e) {
    float turn_2 = sign((((b_8.x - a_10.x) * (c_3.y - a_10.y)) - ((b_8.y - a_10.y) * (c_3.x - a_10.x))));
    float _e21 = off_side(p_37, a_10, b_8, turn_2);
    float _e22 = off_side(p_37, b_8, c_3, turn_2);
    float _e24 = off_side(p_37, c_3, e, turn_2);
    float _e25 = off_side(p_37, e, a_10, turn_2);
    return max(max(_e21, _e22), max(_e24, _e25));
}

vec2 seen(float along_1, float across, float out_) {
    return vec2(((along_1 * 0.93) - (out_ * 0.36)), across);
}

vec4 over(vec4 under, vec3 c_4, float a_11) {
    return mix(under, vec4(c_4, 1.0), a_11);
}

vec3 in_box(vec2 p_40, vec4 c_6, float r_4) {
    vec2 n_2 = vec2(0.0);
    vec2 half_2 = (c_6.zw * 0.5);
    vec2 v_5 = ((p_40 - c_6.xy) - half_2);
    vec2 q_4 = ((abs(v_5) - half_2) + vec2(r_4));
    float in_1 = ((r_4 - length(max(q_4, vec2(0.0)))) - min(max(q_4.x, q_4.y), 0.0));
    n_2 = ((q_4.x > q_4.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
    if ((min(q_4.x, q_4.y) > 0.0)) {
        n_2 = (q_4 / vec2(max(length(q_4), 0.001)));
    }
    vec2 _e45 = n_2;
    return vec3((_e45 * mix(vec2(-1.0), vec2(1.0), greaterThan(v_5, vec2(0.0)))), in_1);
}

vec3 in_card(vec2 p_41, vec4 c_7) {
    vec3 _e3 = in_box(p_41, c_7, 10.0);
    return _e3;
}

float halved(int i_26) {
    return ((i_26 == 0) ? 430.0 : 230.0);
}

vec4 laid(vec2 px_4, vec3 light) {
    vec3 c_10 = vec3(0.0);
    c_10 = min(light, vec3(0.95));
    float _e7 = c_10.x;
    float _e9 = c_10.y;
    float _e11 = c_10.z;
    float a_13 = max(_e7, max(_e9, _e11));
    if ((a_13 < 0.002)) {
        return vec4(0.0);
    }
    vec3 _e18 = c_10;
    float _e19 = hash12_(px_4);
    c_10 = max((_e18 + vec3(((_e19 - 0.5) / 255.0))), vec3(0.0));
    vec3 _e29 = c_10;
    float _e31 = c_10.x;
    float _e33 = c_10.y;
    float _e35 = c_10.z;
    return vec4(_e29, max(a_13, max(_e31, max(_e33, _e35))));
}

void main() {
    uint i_1 = uint(gl_VertexID);
    uint card = (uint(gl_InstanceID) + naga_vs_first_instance);
    Pane _tmp_return = Pane(vec4(float(((int((i_1 & 1u)) * 4) - 1)), float(((int((i_1 >> 1u)) * 4) - 1)), 0.0, 1.0), int(card));
    gl_Position = _tmp_return.at;
    _vs2fs_location0 = _tmp_return.card;
    return;
}

