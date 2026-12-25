#version 300 es

precision highp float;
precision highp int;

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

layout(std140) uniform Told { vec4 _group_0_binding_0_fs[263]; };

uniform highp sampler2D mould;

float thick = 0.0;

float bright = 0.0;

vec2 side_1 = vec2(0.0);

vec3 shine = vec3(0.0);

layout(location = 0) out vec4 _fs2p_location0;
layout(location = 1) out vec4 _fs2p_location1;
layout(location = 2) out vec4 _fs2p_location2;
layout(location = 3) out vec4 _fs2p_location3;

vec4 card_at(int i_4) {
    vec4 _e12 = _group_0_binding_0_fs[((i_4 >= 10) ? ((259 + i_4) - 10) : (11 + i_4))];
    return _e12;
}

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

vec2 in_pools(vec2 px) {
    vec4 _e3 = _group_0_binding_0_fs[0];
    vec2 res = _e3.xy;
    float least = min(res.x, res.y);
    float _e24 = _group_0_binding_0_fs[1].x;
    float _e31 = _group_0_binding_0_fs[1].y;
    return (((vec2((px.x - (0.5 * res.x)), ((0.5 * res.y) - px.y)) / vec2(least)) - vec2(_e24, 0.0)) / vec2(_e31));
}

vec3 pools(vec2 p_3) {
    vec3 f = vec3(0.0);
    int i_5 = 0;
    bool local_2 = false;
    float _e4 = _group_0_binding_0_fs[0].z;
    float t = (_e4 + 6.0);
    vec2 w1_ = vec2(1.9, 4.7);
    vec2 w2_ = vec2(5.3, -2.3);
    vec2 w3_ = vec2(-3.7, 10.1);
    vec2 w4_ = vec2(9.3, 4.1);
    float a1_ = (dot(w1_, p_3) + (t * 0.16));
    float a2_ = (dot(w2_, p_3) - (t * 0.13));
    float a3_ = (dot(w3_, p_3) + (t * 0.18));
    float a4_ = (dot(w4_, p_3) + (t * 0.15));
    vec2 h_2 = (p_3 + (0.6 * vec2(((0.09 * sin(a1_)) + (0.012 * sin(a3_))), ((0.078 * sin(a2_)) + (0.012 * sin(a4_))))));
    vec2 bx = (vec2(1.0, 0.0) + (0.6 * (((0.09 * cos(a1_)) * w1_) + ((0.012 * cos(a3_)) * w3_))));
    vec2 by = (vec2(0.0, 1.0) + (0.6 * (((0.078 * cos(a2_)) * w2_) + ((0.012 * cos(a4_)) * w4_))));
    bool loop_init = true;
    while(true) {
        if (!loop_init) {
            int _e175 = i_5;
            i_5 = (_e175 + 1);
        }
        loop_init = false;
        int _e88 = i_5;
        if ((_e88 < 8)) {
        } else {
            break;
        }
        {
            int _e92 = i_5;
            vec4 m_1 = _group_0_binding_0_fs[(37 + _e92)];
            int _e98 = i_5;
            vec4 a_13 = _group_0_binding_0_fs[(21 + (_e98 * 2))];
            int _e106 = i_5;
            vec4 b_9 = _group_0_binding_0_fs[(22 + (_e106 * 2))];
            vec3 _e113 = f;
            vec3 _e124 = push((h_2 - a_13.xy), (((a_13.z * a_13.z) * a_13.z) * a_13.z), m_1.xy);
            vec3 _e135 = push((h_2 - b_9.xy), (((b_9.z * b_9.z) * b_9.z) * b_9.z), m_1.zw);
            f = (_e113 + (_e124 + _e135));
            int _e139 = i_5;
            vec4 two = _group_0_binding_0_fs[(45 + (_e139 / 2))];
            int _e148 = i_5;
            vec2 r_5 = (((_e148 - 2 * (_e148 / 2)) == 1) ? two.zw : two.xy);
            if ((r_5.x > 0.002)) {
                vec3 _e157 = f;
                int _e159 = i_5;
                vec4 _e163 = _group_0_binding_0_fs[(21 + _e159)];
                int _e166 = i_5;
                vec4 _e170 = _group_0_binding_0_fs[(29 + _e166)];
                vec3 _e172 = thread(h_2, _e163.xy, _e170.xy, r_5);
                f = (_e157 + _e172);
            }
        }
    }
    vec4 _e178 = card_at(12);
    if ((_e178.w > 0.0)) {
        float _e185 = _group_0_binding_0_fs[0].x;
        float _e189 = _group_0_binding_0_fs[0].y;
        float _e194 = _group_0_binding_0_fs[1].y;
        float _e199 = _group_0_binding_0_fs[1].z;
        float unit = ((min(_e185, _e189) * _e194) / _e199);
        float r_6 = max(0.3, (((_e178.w * 0.5) + 30.0) / unit));
        float _e217 = _group_0_binding_0_fs[1].z;
        vec2 _e219 = in_pools((vec2(0.0, (_e178.y - 14.0)) * _e217));
        float _e223 = _group_0_binding_0_fs[0].x;
        float _e230 = _group_0_binding_0_fs[1].z;
        vec2 _e233 = in_pools(vec2(_e223, ((_e178.y - 14.0) * _e230)));
        vec3 _e234 = f;
        vec3 _e241 = thread(h_2, (_e219 - vec2(r_6, r_6)), (_e233 + vec2(r_6, -(r_6))), vec2(r_6));
        f = (_e234 + _e241);
    }
    vec4 _e244 = card_at(0);
    float _e248 = _group_0_binding_0_fs[0].x;
    float _e252 = _group_0_binding_0_fs[1].z;
    float w_3 = (_e248 / _e252);
    if ((_e244.w > 0.0)) {
        local_2 = (w_3 < 700.0);
    } else {
        local_2 = false;
    }
    bool _e262 = local_2;
    if (_e262) {
        float _e266 = _group_0_binding_0_fs[0].z;
        float slow = (_e266 * 0.35);
        float _e272 = _group_0_binding_0_fs[0].x;
        float _e276 = _group_0_binding_0_fs[0].y;
        float _e281 = _group_0_binding_0_fs[1].y;
        float _e286 = _group_0_binding_0_fs[1].z;
        float least_1 = ((min(_e272, _e276) * _e281) / _e286);
        float _e301 = _group_0_binding_0_fs[1].z;
        vec2 _e303 = in_pools((vec2((w_3 + 12.0), ((_e244.y - 36.0) + (4.0 * sin(slow)))) * _e301));
        float _e319 = _group_0_binding_0_fs[1].z;
        vec2 _e321 = in_pools((vec2((w_3 * (0.66 + (0.05 * sin((slow * 0.7))))), (_e244.y - 3.0)) * _e319));
        vec3 _e322 = f;
        vec3 _e328 = thread(h_2, _e303, _e321, (vec2(36.0, 22.0) / vec2(least_1)));
        f = (_e322 + _e328);
    }
    float _e331 = f.x;
    float _e333 = f.y;
    float _e336 = f.z;
    f = vec3(_e331, ((bx * _e333) + (by * _e336)));
    float _e341 = f.x;
    float q_3 = inversesqrt(sqrt(_e341));
    float _e347 = f.x;
    vec3 _e349 = f;
    return vec3(q_3, (((-0.25 * q_3) / _e347) * _e349.yz));
}

float letters(vec2 p_4, int i_6) {
    vec4 _e6 = _group_0_binding_0_fs[(4 + i_6)];
    vec4 _e9 = _group_0_binding_0_fs[121];
    vec4 c_13 = ((i_6 == 3) ? _e9 : _e6);
    vec2 at_2 = ((p_4 + vec2(0.24)) * FINE);
    vec2 in_1 = clamp(at_2, vec2(0.5), (c_13.yz - vec2(0.5)));
    vec4 _e33 = _group_0_binding_0_fs[2];
    vec4 _e37 = textureLod(mould, vec2(((in_1 + vec2(0.0, c_13.x)) / _e33.yz)), 0.0);
    return (_e37.x + (length((at_2 - in_1)) / FINE));
}

float join(float a_3, float b_2, float k) {
    float h_3 = (max((k - abs((a_3 - b_2))), 0.0) / k);
    return (min(a_3, b_2) - (((h_3 * h_3) * k) * 0.25));
}

float word(vec2 p_5, int i_7) {
    bool local_3 = false;
    bool local_4 = false;
    bool local_5 = false;
    vec2 q = vec2(0.0);
    float gone = 0.0;
    float near = 9.0;
    int j = 0;
    if ((i_7 == 0)) {
        float _e9 = _group_0_binding_0_fs[121].w;
        local_3 = (_e9 < 0.5);
    } else {
        local_3 = false;
    }
    bool _e13 = local_3;
    int shape = (_e13 ? 3 : i_7);
    float size = _group_0_binding_0_fs[(4 + i_7)].w;
    vec4 level = _group_0_binding_0_fs[(7 + i_7)];
    float _e30 = _group_0_binding_0_fs[2].x;
    vec2 g = ((p_5 - vec2(_e30, level.x)) / vec2(size));
    if (!((g.y < -1.5))) {
        local_4 = (g.y > 2.5);
    } else {
        local_4 = true;
    }
    bool _e46 = local_4;
    if (_e46) {
        return ((abs((g.y - 0.5)) - 0.5) * size);
    }
    float _e54 = letters(g, shape);
    float still = (_e54 - 0.01);
    if ((level.y <= 0.0)) {
        local_5 = (level.z >= 1.0);
    } else {
        local_5 = false;
    }
    bool _e66 = local_5;
    if (_e66) {
        return (still * size);
    }
    float deep_1 = clamp((g.y / 0.96), 0.0, 1.0);
    float _e81 = vnoise(vec2(((g.x * 5.0) + 3.0), 1.5));
    float _e89 = vnoise(vec2((g.x * 13.0), 7.5));
    float grain = ((_e81 * 0.65) + (_e89 * 0.35));
    q = g;
    float run = ((level.y * (1.0 - level.y)) * 4.0);
    float _e102 = q.y;
    q.y = (_e102 - ((((run * 0.45) * grain) * grain) * smoothstep(-0.1, 1.2, g.y)));
    float left = ((0.62 * deep_1) + (0.38 * grain));
    gone = smoothstep(left, (left + 0.25), (level.y * 1.25));
    if ((level.z < 1.0)) {
        bool loop_init_1 = true;
        while(true) {
            if (!loop_init_1) {
                int _e154 = j;
                j = (_e154 + 1);
            }
            loop_init_1 = false;
            int _e132 = j;
            if ((_e132 < 6)) {
            } else {
                break;
            }
            {
                float _e135 = near;
                int _e139 = j;
                int _e145 = j;
                int _e146 = (_e145 + i_7);
                near = min(_e135, abs(((((g.x / level.w) - float(_e139)) - 0.5) - APART[(_e146 - 6 * (_e146 / 6))])));
            }
        }
        float _e156 = near;
        float late = (((0.64 * min((_e156 / 0.8), 1.0)) + (0.2 * deep_1)) + (0.16 * grain));
        float _e169 = gone;
        gone = max(_e169, (1.0 - smoothstep(late, (late + 0.25), (level.z * 1.25))));
    }
    vec2 _e179 = q;
    float _e180 = letters(_e179, shape);
    float _e183 = gone;
    float _e187 = gone;
    return ((((_e180 - 0.01) + (0.1 * _e183)) + (1.2 * smoothstep(0.75, 1.0, _e187))) * size);
}

vec2 stream(vec2 p_6, int i_8) {
    float d_1 = 0.0;
    float r_1 = 0.0;
    vec4 a_14 = _group_0_binding_0_fs[(49 + (i_8 * 2))];
    vec4 b_10 = _group_0_binding_0_fs[(50 + (i_8 * 2))];
    float y = clamp(p_6.y, min(b_10.y, b_10.x), b_10.x);
    float long_1 = max((a_14.w - a_14.z), 1.0);
    float t_1 = clamp(((y - a_14.z) / long_1), 0.0, 1.0);
    float loose = (smoothstep(0.0, 90.0, (y - a_14.z)) * smoothstep(0.0, 90.0, (a_14.w - y)));
    float _e53 = _group_0_binding_0_fs[0].z;
    float _e65 = _group_0_binding_0_fs[0].z;
    float sway = ((sin((((y * 0.011) + (b_10.w * 6.0)) + (_e53 * 0.5))) * 8.0) + (sin((((y * 0.027) - (_e65 * 0.9)) + (b_10.w * 11.0))) * 2.5));
    float x_1 = (mix(a_14.x, a_14.y, ((t_1 * t_1) * (3.0 - (2.0 * t_1)))) + (sway * loose));
    float lean = (((((a_14.y - a_14.x) * 6.0) * t_1) * (1.0 - t_1)) / long_1);
    d_1 = length((p_6 - vec2(x_1, y)));
    if ((y == p_6.y)) {
        float _e104 = d_1;
        d_1 = (_e104 / sqrt((1.0 + (lean * lean))));
    }
    float _e110 = d_1;
    if ((_e110 > 40.0)) {
        float _e113 = d_1;
        return vec2((_e113 - b_10.z), b_10.z);
    }
    float _e126 = _group_0_binding_0_fs[0].z;
    float _e133 = vnoise(vec2(((b_10.w * 17.0) + 0.5), ((y - (_e126 * 170.0)) * 0.021)));
    r_1 = (b_10.z * (0.55 + (((1.25 * _e133) * _e133) * _e133)));
    float _e143 = r_1;
    r_1 = (_e143 + ((b_10.z * 1.25) * exp(((y - b_10.x) / 10.0))));
    float _e154 = r_1;
    r_1 = (_e154 * mix(0.25, 1.0, smoothstep(0.0, 70.0, ((y - b_10.y) + ((b_10.y > (a_14.z + 1.0)) ? 0.0 : 70.0)))));
    float _e173 = d_1;
    float _e174 = r_1;
    float _e176 = r_1;
    return vec2((_e173 - _e174), _e176);
}

float liquid(vec2 p_7) {
    float d_2 = 900.0;
    float all_ = 1e-5;
    float sum = 6e-5;
    int i_9 = 0;
    int i_10 = 0;
    bool loop_init_2 = true;
    while(true) {
        if (!loop_init_2) {
            int _e37 = i_9;
            i_9 = (_e37 + 1);
        }
        loop_init_2 = false;
        int _e9 = i_9;
        if ((_e9 < 3)) {
        } else {
            break;
        }
        {
            int _e13 = i_9;
            float size_1 = _group_0_binding_0_fs[(4 + _e13)].w;
            int _e19 = i_9;
            float _e20 = word(p_7, _e19);
            float _e21 = d_2;
            float _e24 = join(_e21, _e20, (0.07 * size_1));
            d_2 = _e24;
            float w_4 = exp((-(_e20) / 4.0));
            float _e29 = all_;
            all_ = (_e29 + w_4);
            float _e31 = sum;
            sum = (_e31 + ((w_4 * 0.04) * size_1));
        }
    }
    bool loop_init_3 = true;
    while(true) {
        if (!loop_init_3) {
            int _e70 = i_10;
            i_10 = (_e70 + 1);
        }
        loop_init_3 = false;
        int _e41 = i_10;
        float _e45 = _group_0_binding_0_fs[2].w;
        if ((_e41 < int(_e45))) {
        } else {
            break;
        }
        {
            int _e48 = i_10;
            vec2 _e49 = stream(p_7, _e48);
            float _e50 = d_2;
            float _e53 = join(_e50, _e49.x, 8.0);
            d_2 = _e53;
            float w_5 = exp((-(_e49.x) / 4.0));
            float _e59 = all_;
            all_ = (_e59 + w_5);
            float _e61 = sum;
            sum = (_e61 + (w_5 * max((_e49.y * 0.9), 2.5)));
        }
    }
    float _e73 = sum;
    float _e74 = all_;
    thick = (_e73 / _e74);
    float _e76 = d_2;
    return _e76;
}

float button(vec2 p_8) {
    vec4 c_14 = _group_0_binding_0_fs[10];
    float _e7 = _group_0_binding_0_fs[0].z;
    float slow_1 = (_e7 * 0.1);
    float _e15 = vnoise(((p_8 * 0.013) + vec2(slow_1, 3.0)));
    float _e22 = vnoise(((p_8 * 0.041) + vec2(9.0, -(slow_1))));
    float wave = ((_e15 + (0.5 * _e22)) - 0.75);
    vec2 q_4 = ((abs(((p_8 - c_14.xy) - (c_14.zw * 0.5))) - (c_14.zw * 0.5)) + vec2(12.0));
    return (((length(max(q_4, vec2(0.0))) + min(max(q_4.x, q_4.y), 0.0)) - 13.0) - (2.0 * wave));
}

vec4 lamp(int i_11) {
    vec4 _e7 = _group_0_binding_0_fs[(122 + (i_11 * 2))];
    return _e7;
}

vec4 own(int i_12) {
    vec4 _e7 = _group_0_binding_0_fs[(123 + (i_12 * 2))];
    return _e7;
}

vec3 hue(int i_13) {
    switch(i_13) {
        case 0: {
            return vec3(1.0, 0.58, 0.14);
        }
        case 1: {
            return vec3(0.8, 0.9, 1.0);
        }
        case 2: {
            return vec3(1.0, 0.66, 0.3);
        }
        default: {
            vec4 _e22 = own(3);
            return mix(vec3(1.0, 0.66, 0.3), vec3(0.66, 0.8, 1.0), _e22.x);
        }
    }
}

float fall(float far, float half_way) {
    float k_3 = (far / half_way);
    return (1.0 / (1.0 + (k_3 * k_3)));
}

float drop(float far_1, float half_way_1) {
    float k_4 = (far_1 / half_way_1);
    return (1.0 / (1.0 + ((k_4 * k_4) * (0.45 + (0.55 * k_4)))));
}

vec2 before_glass(vec2 p_9) {
    vec4 _e2 = lamp(1);
    vec2 v_4 = (p_9 - _e2.xy);
    vec4 _e6 = own(1);
    vec2 to_1 = _e6.xy;
    return vec2(dot(v_4, to_1), dot(v_4, vec2(-(to_1.y), to_1.x)));
}

float between_flaps(vec2 q_1) {
    float near_2 = (14.5 + ((max((q_1.x + 5.22), 0.0) * 0.29) / 0.8256));
    float far_3 = (14.5 + ((max((q_1.x - 5.22), 0.0) * 0.29) / 1.0344));
    float soft_2 = (0.6 + (0.045 * max(q_1.x, 0.0)));
    return (1.0 - smoothstep((min(far_3, (near_2 - 1.2)) - soft_2), (near_2 + soft_2), abs(q_1.y)));
}

float film(vec2 p_10) {
    vec4 _e2 = lamp(1);
    float m_2 = _e2.w;
    vec2 _e4 = before_glass(p_10);
    float half_2 = (14.5 * m_2);
    if ((_e4.x <= (-5.0 * m_2))) {
        return 0.0;
    }
    float far_4 = max(_e4.x, 0.0);
    float wide = (half_2 + (far_4 * 0.29));
    float _e20 = between_flaps((_e4 / vec2(m_2)));
    float _e39 = drop(far_4, (520.0 * m_2));
    return ((((_e20 * smoothstep((-5.0 * m_2), (1.0 * m_2), _e4.x)) * (0.45 + (0.55 * sqrt((half_2 / wide))))) * 1.25) * _e39);
}

float rays(vec2 p_11) {
    vec4 _e2 = lamp(1);
    float m_3 = _e2.w;
    vec2 _e4 = before_glass(p_11);
    vec2 q_5 = (_e4 / vec2(m_3));
    float far_5 = max(q_5.x, 0.0);
    float way = (q_5.y / (14.5 + (far_5 * 0.29)));
    float _e23 = _group_0_binding_0_fs[0].z;
    float _e27 = vnoise(vec2(((way * 5.5) + 20.0), (_e23 * 0.11)));
    float _e37 = _group_0_binding_0_fs[0].z;
    float _e43 = vnoise(vec2(((way * 15.0) + 50.0), (7.0 + (_e37 * 0.17))));
    float some = ((0.6 * _e27) + (0.4 * _e43));
    return (1.0 + (((some - 0.5) * 0.52) * smoothstep(6.0, 90.0, far_5)));
}

float beam(int i_14, vec2 p_12) {
    vec4 _e2 = lamp(i_14);
    vec2 v_5 = (p_12 - _e2.xy);
    float far_6 = max(length(v_5), 1.0);
    vec4 _e8 = lamp(i_14);
    float m_4 = _e8.w;
    switch(i_14) {
        case 0: {
            float _e12 = fall(far_6, (190.0 * m_4));
            vec4 _e16 = own(0);
            return (((1.15 * _e12) * smoothstep(-0.9, 0.2, (dot(v_5, _e16.zw) / far_6))) * smoothstep(1200.0, 800.0, (far_6 / m_4)));
        }
        case 1: {
            float _e29 = film(p_12);
            return _e29;
        }
        case 2: {
            float _e32 = fall(far_6, (165.0 * m_4));
            return ((0.85 * _e32) * smoothstep(750.0, 380.0, (far_6 / m_4)));
        }
        default: {
            float _e42 = fall(far_6, (165.0 * m_4));
            return ((0.85 * _e42) * smoothstep(1400.0, 600.0, (far_6 / m_4)));
        }
    }
}

float reach(int i_15, vec2 p_13) {
    vec4 _e2 = lamp(i_15);
    vec2 v_6 = (p_13 - _e2.xy);
    float far_7 = max(length(v_6), 1.0);
    vec4 _e8 = own(i_15);
    float ahead = (dot(v_6, _e8.xy) / far_7);
    switch(i_15) {
        case 0: {
            float _e13 = drop(far_7, 700.0);
            return min((1.9 * _e13), 1.0);
        }
        case 1: {
            float _e19 = drop(far_7, 520.0);
            return (min((1.6 * _e19), 1.0) * mix(0.42, 1.0, smoothstep(-0.4, 0.7, ahead)));
        }
        default: {
            float _e32 = drop(far_7, 380.0);
            return min((1.3 * _e32), 0.85);
        }
    }
}

void lit(vec2 p_14) {
    float all_1 = 0.0;
    float most = 1.0;
    float w = 0.0;
    int i_16 = 0;
    float rest = _group_0_binding_0_fs[0].w;
    w = (rest * 0.4);
    float _e16 = w;
    side_1 = (vec2(-0.866, 0.5) * _e16);
    float _e20 = w;
    shine = (SHINE * _e20);
    bool loop_init_4 = true;
    while(true) {
        if (!loop_init_4) {
            int _e78 = i_16;
            i_16 = (_e78 + 1);
        }
        loop_init_4 = false;
        int _e24 = i_16;
        if ((_e24 < 4)) {
        } else {
            break;
        }
        {
            int _e27 = i_16;
            vec4 _e28 = lamp(_e27);
            if ((_e28.z <= 0.0)) {
                continue;
            }
            int _e32 = i_16;
            float _e33 = reach(_e32, p_14);
            float r_7 = (_e33 * _e28.z);
            vec2 v_7 = (_e28.xy - p_14);
            float _e38 = all_1;
            all_1 = (_e38 + r_7);
            float _e40 = w;
            w = (_e40 + r_7);
            float _e42 = most;
            most = max(_e42, _e28.z);
            vec2 _e46 = side_1;
            side_1 = (_e46 + ((vec2(v_7.x, -(v_7.y)) / vec2(sqrt((dot(v_7, v_7) + 22500.0)))) * r_7));
            vec3 _e60 = shine;
            int _e61 = i_16;
            vec3 _e62 = hue(_e61);
            int _e71 = i_16;
            shine = (_e60 + (((_e71 == 0) ? vec3(1.0, 0.74, 0.32) : mix(_e62, vec3(1.0), 0.15)) * r_7));
        }
    }
    float _e83 = all_1;
    float _e84 = most;
    bright = (rest + ((1.0 - rest) * min(_e83, _e84)));
    vec2 _e89 = side_1;
    float _e90 = w;
    side_1 = (_e89 / vec2(_e90));
    vec3 _e94 = shine;
    float _e95 = w;
    shine = (_e94 / vec3(_e95));
    return;
}

vec3 sodium(float much) {
    return (vec3(1.0) - exp((-(much) * vec3(3.0, 1.1, 0.09))));
}

float mist(vec2 p_15) {
    vec4 _e2 = lamp(0);
    vec2 v_8 = (p_15 - _e2.xy);
    float far_8 = (length(v_8) / _e2.w);
    vec4 _e9 = own(0);
    float below = smoothstep(-0.75, 0.8, (dot(v_8, _e9.zw) / max(length(v_8), 1.0)));
    float _e22 = _group_0_binding_0_fs[0].z;
    float _e28 = _group_0_binding_0_fs[0].z;
    vec2 drift = vec2((_e22 * 0.035), (-(_e28) * 0.05));
    float _e47 = vnoise(((vec2((v_8.x + (0.6 * v_8.y)), (v_8.y - (0.6 * v_8.x))) * 0.0052) + drift));
    float _e66 = vnoise(((vec2((v_8.x - (0.4 * v_8.y)), (v_8.y + (0.4 * v_8.x))) * 0.013) - drift));
    float uneven_1 = ((0.84 + (0.22 * _e47)) + (0.1 * _e66));
    float _e88 = fall(far_8, 420.0);
    return (((((0.34 * exp((-(far_8) / 62.0))) + (mix(0.1, 0.34, below) * exp((-(far_8) / 185.0)))) + ((0.035 * below) * _e88)) * uneven_1) * smoothstep(1200.0, 800.0, far_8));
}

float rises(float in_, float round_) {
    float k_5 = (1.0 - clamp((in_ / round_), 0.0, 1.0));
    return sqrt((1.0 - (k_5 * k_5)));
}

vec2 towards(vec2 p_19, vec4 a_5) {
    vec2 to_2 = ((a_5.xy - p_19) / vec2((64.0 * a_5.w)));
    return (to_2 * min(1.0, (3.0 / max(length(to_2), 0.01))));
}

float hides(float d_3, float r_2, float soft_1) {
    return ((smoothstep(soft_1, -(min(r_2, soft_1)), d_3) * r_2) / (r_2 + (0.4 * soft_1)));
}

float behind_pole(vec2 p_20, float z) {
    bool local_6 = false;
    vec4 _e3 = lamp(0);
    float m_5 = _e3.w;
    float t_2 = (((42.0 * m_5) - z) / ((64.0 * m_5) - z));
    if (!((_e3.z <= 0.0))) {
        local_6 = (t_2 <= 0.0);
    } else {
        local_6 = true;
    }
    bool _e21 = local_6;
    if (_e21) {
        return 0.0;
    }
    vec2 q_6 = (p_20 + ((_e3.xy - p_20) * t_2));
    float down = ((q_6.y - _e3.y) / m_5);
    float r_8 = (mix(1.9, 3.4, clamp((down / 420.0), 0.0, 1.0)) * m_5);
    vec4 _e42 = own(0);
    float _e52 = hides((abs((q_6.x - _e42.x)) - r_8), r_8, (0.6 + ((6.0 * m_5) * t_2)));
    vec4 _e58 = own(0);
    vec4 _e61 = own(0);
    return ((_e52 * smoothstep(0.0, 46.0, down)) * smoothstep(_e58.y, (_e61.y - 90.0), q_6.y));
}

float in_bowl(vec2 q_2) {
    return max((length((q_2 * vec2(1.0, 1.25))) - 11.0), (-1.5 - q_2.y));
}

vec3 glare(vec2 p_22) {
    bool local_11 = false;
    vec4 _e2 = lamp(0);
    vec2 v_9 = ((p_22 - _e2.xy) / vec2(_e2.w));
    vec4 _e9 = own(0);
    vec2 faces = _e9.zw;
    vec2 q_7 = vec2(dot(v_9, vec2(faces.y, -(faces.x))), dot(v_9, faces));
    float _e18 = in_bowl(q_7);
    float far_9 = max(_e18, 0.0);
    if (!((_e2.z <= 0.0))) {
        local_11 = (far_9 > 180.0);
    } else {
        local_11 = true;
    }
    bool _e30 = local_11;
    if (_e30) {
        return vec3(0.0);
    }
    float open = mix(0.12, 1.0, smoothstep(-0.8, 0.3, (q_7.y / max(length(q_7), 1.0))));
    float ball = ((smoothstep(3.5, -0.5, _e18) * min(_e2.z, 1.0)) * smoothstep(-2.5, -0.5, q_7.y));
    vec3 _e76 = sodium((((((0.9 * exp((-(far_9) / 8.5))) + (0.43 * exp((-(far_9) / 27.0)))) * open) * _e2.z) * smoothstep(180.0, 110.0, far_9)));
    return mix(_e76, vec3(1.0, 0.985, 0.9), ball);
}

vec3 filmed(vec2 p_23, float uneven, float dark) {
    bool local_12 = false;
    bool local_13 = false;
    float beam_1 = 0.0;
    vec4 _e4 = lamp(1);
    vec2 _e5 = before_glass(p_23);
    vec2 q_8 = (_e5 / vec2(_e4.w));
    if (!((_e4.z <= 0.0))) {
        local_12 = (q_8.x < -16.0);
    } else {
        local_12 = true;
    }
    bool _e19 = local_12;
    if (!(_e19)) {
        local_13 = (q_8.x > 2600.0);
    } else {
        local_13 = true;
    }
    bool _e27 = local_13;
    if (_e27) {
        return vec3(0.0);
    }
    float near_3 = length(max((abs(q_8) - vec2(5.0, 14.5)), vec2(0.0)));
    float _e39 = film(p_23);
    beam_1 = ((_e39 * (0.24 + (0.46 * exp((-(max(q_8.x, 0.0)) / 40.0))))) * uneven);
    float _e54 = beam_1;
    if ((_e54 > 0.002)) {
        float _e57 = beam_1;
        float _e58 = rays(p_23);
        beam_1 = (_e57 * _e58);
    }
    if (false) {
        vec3 _e62 = hue(1);
        float _e65 = film(p_23);
        return (((((_e62 * _e4.z) * _e65) * 0.26) * smoothstep(50.0, 260.0, q_8.x)) * (1.0 - (0.95 * dark)));
    }
    float _e79 = beam_1;
    beam_1 = (_e79 * (1.0 - (0.88 * dark)));
    vec3 _e86 = hue(1);
    float _e89 = beam_1;
    return ((_e86 * _e4.z) * (_e89 + (((0.3 * exp((-(near_3) / 8.0))) + (0.07 * exp((-(near_3) / 34.0)))) * smoothstep(-16.0, 6.0, q_8.x))));
}

float behind_word(vec2 p_24, float off_1, float on_word) {
    bool local_14 = false;
    bool local_15 = false;
    vec4 _e4 = lamp(1);
    if (!((_e4.z <= 0.0))) {
        local_14 = (off_1 >= 44.0);
    } else {
        local_14 = true;
    }
    bool _e14 = local_14;
    if (!(_e14)) {
        local_15 = (on_word >= 1.0);
    } else {
        local_15 = true;
    }
    bool _e21 = local_15;
    if (_e21) {
        return 0.0;
    }
    float _e23 = film(p_24);
    float there_1 = (smoothstep(0.02, 0.14, _e23) * min(_e4.z, 1.0));
    if ((there_1 <= 0.0)) {
        return 0.0;
    }
    vec2 v_10 = (p_24 - _e4.xy);
    float long_2 = max(length(v_10), 1.0);
    vec2 back = (v_10 * min((7.0 / (64.0 * _e4.w)), (20.0 / long_2)));
    float _e61 = word((p_24 - back), 1);
    return ((there_1 * (1.0 - on_word)) * smoothstep((1.0 + (0.004 * long_2)), (-1.0 - (0.004 * long_2)), _e61));
}

float thrown(vec2 p_25, vec4 a_6) {
    bool local_16 = false;
    bool local_17 = false;
    float size_2 = _group_0_binding_0_fs[6].w;
    vec4 level_1 = _group_0_binding_0_fs[9];
    if (!((p_25.y < (level_1.x - (0.5 * size_2))))) {
        local_16 = (p_25.y > (level_1.x + (1.7 * size_2)));
    } else {
        local_16 = true;
    }
    bool _e25 = local_16;
    if (!(_e25)) {
        float _e33 = _group_0_binding_0_fs[2].x;
        local_17 = (p_25.x > (_e33 + (((level_1.w * 6.0) + 0.6) * size_2)));
    } else {
        local_17 = true;
    }
    bool _e43 = local_17;
    if (_e43) {
        return 0.0;
    }
    vec2 v_11 = (p_25 - a_6.xy);
    float long_3 = length(v_11);
    vec2 back_1 = (v_11 * min(0.13, ((19.0 * a_6.w) / max(long_3, 1.0))));
    float soft_3 = (0.8 + (0.014 * long_3));
    float _e64 = word((p_25 - back_1), 2);
    return (0.9 * smoothstep(soft_3, -(soft_3), _e64));
}

float arc(vec2 p_26, vec2 a_7, vec2 b_3, float seed) {
    vec2 l_2 = (b_3 - a_7);
    float long_4 = max(length(l_2), 1.0);
    vec2 way_1 = (l_2 / vec2(long_4));
    float along_2 = (dot((p_26 - a_7), way_1) / long_4);
    float t_3 = clamp(along_2, 0.0, 1.0);
    float _e21 = vnoise(vec2((t_3 * 6.0), (seed * 13.7)));
    float _e33 = vnoise(vec2((t_3 * 19.0), ((seed * 7.1) + 40.0)));
    float bend = (((((_e21 - 0.5) * 0.42) + ((_e33 - 0.5) * 0.2)) * long_4) * sqrt(max(((4.0 * t_3) * (1.0 - t_3)), 0.0)));
    float off_3 = (dot((p_26 - a_7), vec2(-(way_1.y), way_1.x)) - bend);
    return length(vec2((off_3 * 0.72), ((along_2 - t_3) * long_4)));
}

vec3 ember(float heat, float along, float d_4, float half_) {
    float thin = ((0.38 + (0.42 * heat)) * (1.0 - (0.8 * along)));
    vec3 hot = vec3(1.0, (0.16 + (0.8 * smoothstep(0.05, 0.7, heat))), (0.02 + (0.86 * smoothstep(0.4, 0.95, heat))));
    return (((hot * smoothstep(0.0, 0.18, heat)) * (1.0 - (along * along))) * ((1.7 * clamp((0.5 + ((thin - d_4) / (2.0 * half_))), 0.0, 1.0)) + ((0.1 * heat) * exp((-(d_4) / 1.6)))));
}

vec3 crashed(vec2 p_27) {
    vec3 c = vec3(0.0);
    bool local_18 = false;
    int i_20 = 0;
    bool local_19 = false;
    bool local_20 = false;
    int i_21 = 0;
    vec4 _e5 = lamp(3);
    if ((_e5.z > 0.0)) {
        vec4 _e12 = own(3);
        local_18 = (_e12.x > 0.0);
    } else {
        local_18 = false;
    }
    bool _e17 = local_18;
    if (_e17) {
        float far_10 = (length((p_27 - _e5.xy)) / _e5.w);
        if ((far_10 < 700.0)) {
            vec3 _e25 = c;
            vec3 _e27 = hue(3);
            c = (_e25 + ((mix(_e27, vec3(1.0), 0.35) * _e5.z) * ((0.62 * exp((-(far_10) / 15.0))) + (0.12 * exp((-(far_10) / 70.0))))));
        }
    }
    bool loop_init_5 = true;
    while(true) {
        if (!loop_init_5) {
            int _e158 = i_20;
            i_20 = (_e158 + 1);
        }
        loop_init_5 = false;
        int _e51 = i_20;
        if ((_e51 < 2)) {
        } else {
            break;
        }
        {
            int _e55 = i_20;
            vec4 e_2 = _group_0_binding_0_fs[(138 + (_e55 * 2))];
            int _e63 = i_20;
            vec4 k_6 = _group_0_binding_0_fs[(139 + (_e63 * 2))];
            if (!((k_6.x <= 0.0))) {
                local_19 = (length((p_27 - (0.5 * (e_2.xy + e_2.zw)))) > ((0.6 * length((e_2.zw - e_2.xy))) + 90.0));
            } else {
                local_19 = true;
            }
            bool _e93 = local_19;
            if (_e93) {
                continue;
            }
            float _e97 = arc(p_27, e_2.xy, e_2.zw, k_6.y);
            float _e112 = arc(p_27, e_2.xy, (e_2.zw + (vec2(-0.22, 0.3) * length((e_2.zw - e_2.xy)))), (k_6.y + 9.0));
            vec3 _e113 = c;
            c = (_e113 + (k_6.x * (((vec3(1.3, 1.3, 1.3) * exp(((-(_e97) * _e97) / 0.9))) + (vec3(0.42, 0.62, 1.0) * ((0.6 * exp((-(_e97) / 4.0))) + (0.14 * exp((-(_e97) / 20.0)))))) + (vec3(0.33, 0.418, 0.55) * exp(((-(_e112) * _e112) / 0.35))))));
        }
    }
    vec4 box_1 = _group_0_binding_0_fs[244];
    if (all(greaterThan(p_27, (box_1.xy - vec2(30.0))))) {
        local_20 = all(lessThan(p_27, (box_1.zw + vec2(30.0))));
    } else {
        local_20 = false;
    }
    bool _e178 = local_20;
    if (_e178) {
        bool loop_init_6 = true;
        while(true) {
            if (!loop_init_6) {
                int _e240 = i_21;
                i_21 = (_e240 + 1);
            }
            loop_init_6 = false;
            int _e181 = i_21;
            float _e185 = _group_0_binding_0_fs[245].y;
            if ((_e181 < int(_e185))) {
            } else {
                break;
            }
            {
                int _e189 = i_21;
                vec4 s_1 = _group_0_binding_0_fs[(164 + _e189)];
                vec2 w_6 = (p_27 - s_1.xy);
                vec2 l_3 = -(s_1.zw);
                if ((dot(w_6, w_6) > ((2.0 * dot(l_3, l_3)) + 400.0))) {
                    continue;
                }
                int _e206 = i_21;
                int _e212 = i_21;
                float heat_1 = _group_0_binding_0_fs[(228 + (_e206 / 4))][(_e212 - 4 * (_e212 / 4))];
                float h_4 = clamp((dot(w_6, l_3) / max(dot(l_3, l_3), 0.01)), 0.0, 1.0);
                float d_7 = length((w_6 - (l_3 * h_4)));
                if ((d_7 > 9.0)) {
                    continue;
                }
                vec3 _e230 = c;
                float _e234 = _group_0_binding_0_fs[1].z;
                vec3 _e237 = ember(heat_1, h_4, d_7, (0.5 / _e234));
                c = (_e230 + _e237);
            }
        }
    }
    vec3 _e242 = c;
    return min(_e242, vec3(1.0));
}

vec4 airs(vec2 p_28) {
    vec4 c_1 = vec4(0.0);
    int j_1 = 0;
    bool local_21 = false;
    vec4 _e2 = lamp(0);
    vec2 v_12 = (p_28 - _e2.xy);
    float _e8 = _group_0_binding_0_fs[0].z;
    float _e14 = _group_0_binding_0_fs[0].z;
    vec2 drift_1 = vec2((_e8 * 0.05), (-(_e14) * 0.09));
    float _e33 = vnoise(((vec2((v_12.x + (0.6 * v_12.y)), (v_12.y - (0.6 * v_12.x))) * 0.006) + drift_1));
    float _e48 = vnoise(((vec2((v_12.x - (0.4 * v_12.y)), (v_12.y + (0.4 * v_12.x))) * 0.017) - drift_1));
    float uneven_2 = ((0.86 + (0.18 * _e33)) + (0.1 * _e48));
    c_1 = vec4(0.0, 0.0, 0.0, uneven_2);
    vec4 _e62 = lamp(2);
    if ((_e62.z > 0.0)) {
        vec4 _e68 = lamp(2);
        float _e73 = beam(2, p_28);
        c_1.x = (((0.34 * _e68.z) * _e73) * uneven_2);
    }
    vec4 _e77 = lamp(3);
    if ((_e77.z > 0.0)) {
        vec4 _e83 = lamp(3);
        float _e88 = beam(3, p_28);
        c_1.y = (((0.34 * _e83.z) * _e88) * uneven_2);
    }
    bool loop_init_7 = true;
    while(true) {
        if (!loop_init_7) {
            int _e151 = j_1;
            j_1 = (_e151 + 1);
        }
        loop_init_7 = false;
        int _e93 = j_1;
        if ((_e93 < 3)) {
        } else {
            break;
        }
        {
            int _e97 = j_1;
            vec4 a_15 = _group_0_binding_0_fs[(132 + (_e97 * 2))];
            vec4 _e106 = lamp(2);
            int _e108 = j_1;
            float light_1 = ((_e108 == 0) ? _e106.z : a_15.z);
            int _e116 = j_1;
            float _e123 = _group_0_binding_0_fs[(133 + (_e116 * 2))].z;
            float far_11 = (length((p_28 - a_15.xy)) / _e123);
            if ((light_1 > 0.0)) {
                local_21 = (far_11 < 420.0);
            } else {
                local_21 = false;
            }
            bool _e132 = local_21;
            if (_e132) {
                float _e134 = c_1.z;
                c_1.z = (_e134 + (light_1 * ((0.1 * exp((-(far_11) / 70.0))) + (0.45 * exp((-(far_11) / 17.0))))));
            }
        }
    }
    vec4 _e153 = c_1;
    return _e153;
}

vec2 to_gas(vec2 p_30) {
    vec4 t_4 = _group_0_binding_0_fs[3];
    return vec2((t_4.x - p_30.x), (clamp(p_30.y, (t_4.y + 3.0), (t_4.z - 3.0)) - p_30.y));
}

bool by_tube(vec2 p_31, float near_1) {
    bool local_23 = false;
    float _e5 = _group_0_binding_0_fs[3].x;
    if ((_e5 > 0.0)) {
        float _e13 = _group_0_binding_0_fs[3].x;
        local_23 = ((_e13 - p_31.x) < near_1);
    } else {
        local_23 = false;
    }
    bool _e18 = local_23;
    return _e18;
}

vec3 glow_of_gas(vec2 p_32) {
    vec2 _e1 = to_gas(p_32);
    float far_12 = length(_e1);
    float _e7 = _group_0_binding_0_fs[3].w;
    return min((((GAS * _e7) * ((0.26 * exp((-(far_12) / 22.0))) + (0.12 * exp((-(far_12) / 70.0))))) * smoothstep(300.0, 180.0, far_12)), vec3(1.0));
}

vec3 in_metal(vec2 p_33, vec3 n) {
    vec4 t_5 = _group_0_binding_0_fs[3];
    vec2 _e5 = to_gas(p_33);
    float far_13 = length(_e5);
    float fades = (t_5.w * smoothstep(760.0, 120.0, far_13));
    float dx = (t_5.x - p_33.x);
    vec3 r_9 = vec3(((2.0 * n.z) * n.x), ((-2.0 * n.z) * n.y), (((2.0 * n.z) * n.z) - 1.0));
    float across_1 = dot(normalize((r_9.xz + vec2(0.0001, 0.0))), normalize(vec2(dx, 60.0)));
    float y_1 = (p_33.y + ((r_9.y / max(r_9.x, 0.15)) * dx));
    float ends = (smoothstep((t_5.y - 60.0), (t_5.y + 10.0), y_1) * smoothstep((t_5.z + 60.0), (t_5.z - 10.0), y_1));
    float line = (smoothstep(0.972, 0.997, across_1) * ends);
    float broad = (pow(max(across_1, 0.0), 6.0) * mix(0.35, 1.0, ends));
    float _e79 = fall(far_13, 95.0);
    return (fades * (((mix(GAS, vec3(1.0), 0.45) * line) * (0.5 + (0.5 * _e79))) + ((GAS * broad) * (0.12 + (0.62 * _e79)))));
}

float rod(vec2 p_34, vec2 a_8, vec2 b_6, float ra, float rb) {
    vec2 l_4 = (b_6 - a_8);
    float h_5 = clamp((dot((p_34 - a_8), l_4) / dot(l_4, l_4)), 0.0, 1.0);
    return (length(((p_34 - a_8) - (l_4 * h_5))) - mix(ra, rb, h_5));
}

float slab(vec2 p_35, vec2 half_1, float r_3) {
    vec2 q_9 = ((abs(p_35) - half_1) + vec2(r_3));
    return ((length(max(q_9, vec2(0.0))) + min(max(q_9.x, q_9.y), 0.0)) - r_3);
}

float off_side(vec2 p_36, vec2 a_9, vec2 b_7, float turn) {
    vec2 l_5 = (b_7 - a_9);
    vec2 v_13 = (p_36 - a_9);
    return ((((l_5.y * v_13.x) - (l_5.x * v_13.y)) * turn) / max(length(l_5), 0.001));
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

vec3 given_back(vec2 p_38, float z_1, vec3 n_1) {
    vec3 c_5 = vec3(0.0);
    int i_22 = 0;
    bool local_24 = false;
    bool local_25 = false;
    bool local_26 = false;
    bool local_27 = false;
    bool local_28 = false;
    bool local_29 = false;
    float out_1 = (((2.0 * n_1.z) * n_1.z) - 1.0);
    float seen_1 = smoothstep(0.4, 0.85, out_1);
    if ((seen_1 <= 0.0)) {
        return vec3(0.0);
    }
    vec2 to_3 = (vec2(((2.0 * n_1.z) * n_1.x), ((-2.0 * n_1.z) * n_1.y)) / vec2(max(out_1, 0.2)));
    bool loop_init_8 = true;
    while(true) {
        if (!loop_init_8) {
            int _e144 = i_22;
            i_22 = (_e144 + 1);
        }
        loop_init_8 = false;
        int _e37 = i_22;
        if ((_e37 < 4)) {
        } else {
            break;
        }
        {
            int _e40 = i_22;
            if (!((_e40 == 1))) {
                int _e46 = i_22;
                if ((_e46 == 0)) {
                    local_25 = false;
                } else {
                    local_25 = false;
                }
                bool _e53 = local_25;
                local_24 = _e53;
            } else {
                local_24 = true;
            }
            bool _e55 = local_24;
            if (!(_e55)) {
                int _e59 = i_22;
                if ((_e59 == 2)) {
                    local_27 = false;
                } else {
                    local_27 = false;
                }
                bool _e66 = local_27;
                local_26 = _e66;
            } else {
                local_26 = true;
            }
            bool _e68 = local_26;
            if (!(_e68)) {
                int _e72 = i_22;
                if ((_e72 == 3)) {
                    local_29 = false;
                } else {
                    local_29 = false;
                }
                bool _e79 = local_29;
                local_28 = _e79;
            } else {
                local_28 = true;
            }
            bool _e81 = local_28;
            if (_e81) {
                continue;
            }
            int _e82 = i_22;
            vec4 _e83 = lamp(_e82);
            if ((_e83.z <= 0.0)) {
                continue;
            }
            float far_14 = (length(((p_38 + (to_3 * ((64.0 * _e83.w) - z_1))) - _e83.xy)) / _e83.w);
            if ((far_14 > 150.0)) {
                continue;
            }
            int _e100 = i_22;
            float glass_1 = ((_e100 == 0) ? 12.0 : 9.0);
            vec3 _e106 = c_5;
            int _e107 = i_22;
            vec3 _e108 = hue(_e107);
            int _e123 = i_22;
            vec3 _e124 = hue(_e123);
            c_5 = (_e106 + ((((mix(_e108, vec3(1.0), 0.7) * _e83.z) * 0.95) * smoothstep((glass_1 + 3.0), (glass_1 - 5.0), far_14)) + ((_e124 * _e83.z) * ((0.42 * exp((-(far_14) / 16.0))) + (0.1 * exp((-(far_14) / 50.0)))))));
        }
    }
    vec3 _e146 = c_5;
    return (_e146 * seen_1);
}

vec4 fixtures(vec2 p_39, float sharp) {
    vec4 f_1 = vec4(0.0);
    bool local_30 = false;
    bool local_31 = false;
    bool local_32 = false;
    bool local_33 = false;
    bool local_34 = false;
    float d_5 = 0.0;
    float house = 0.0;
    int j_2 = 0;
    bool local_35 = false;
    bool local_36 = false;
    bool local_37 = false;
    bool local_38 = false;
    bool local_39 = false;
    float glass = 0.0;
    bool local_40 = false;
    bool local_41 = false;
    int i_23 = 0;
    vec3 iron = vec3(0.055, 0.048, 0.052);
    vec4 _e10 = lamp(0);
    vec2 sv = (p_39 - _e10.xy);
    float m_6 = _e10.w;
    vec2 q0_ = (sv / vec2(m_6));
    vec4 _e17 = own(0);
    float x0_ = _e17.x;
    float arm = ((x0_ - _e10.x) / m_6);
    if (STREET_HERE) {
        local_30 = (abs(q0_.x) < (abs(arm) + 21.0));
    } else {
        local_30 = false;
    }
    bool _e32 = local_30;
    if (_e32) {
        local_31 = (q0_.y > -26.0);
    } else {
        local_31 = false;
    }
    bool _e39 = local_31;
    if (_e39) {
        vec4 _e44 = own(0);
        local_32 = (p_39.y < _e44.y);
    } else {
        local_32 = false;
    }
    bool _e48 = local_32;
    if (_e48) {
        float r_10 = (mix(1.9, 3.4, clamp((q0_.y / 420.0), 0.0, 1.0)) * m_6);
        float across_2 = (((x0_ - p_39.x) * sign(arm)) / r_10);
        float down_1 = max(q0_.y, 0.0);
        float line_1 = (smoothstep(0.15, 0.95, across_2) * ((0.75 * exp((-(down_1) / 95.0))) + (0.1 * exp((-(down_1) / 420.0)))));
        vec3 dark_2 = (vec3(0.026, 0.02, 0.018) + (vec3(0.04, 0.038, 0.04) * pow(max((1.0 - abs((across_2 + 0.35))), 0.0), 2.0)));
        float shaft = max((abs((p_39.x - x0_)) - r_10), ((_e10.y + (5.0 * m_6)) - p_39.y));
        vec4 _e114 = f_1;
        vec3 _e119 = sodium(((line_1 * _e10.z) * 0.8));
        vec4 _e126 = own(0);
        vec4 _e129 = own(0);
        vec4 _e136 = over(_e114, (dark_2 + _e119), (smoothstep(0.5, -0.5, (shaft * sharp)) * smoothstep(_e126.y, (_e129.y - 90.0), p_39.y)));
        f_1 = _e136;
        vec4 _e138 = own(0);
        vec2 faces_1 = _e138.zw;
        vec2 q_10 = vec2(dot(q0_, vec2(faces_1.y, -(faces_1.x))), dot(q0_, faces_1));
        vec3 metal_1 = vec3(0.055, 0.05, 0.05);
        float _e157 = rod(q0_, vec2(arm, 6.0), (-9.0 * faces_1), 1.9, 1.9);
        float arm_1 = (_e157 * m_6);
        vec4 _e159 = f_1;
        vec4 _e164 = over(_e159, metal_1, smoothstep(0.5, -0.5, (arm_1 * sharp)));
        f_1 = _e164;
        float hood = (max((length((q_10 * vec2(1.0, 1.15))) - 13.0), (q_10.y + 1.5)) * m_6);
        vec4 _e177 = f_1;
        vec4 _e191 = over(_e177, (metal_1 * (1.0 + (1.6 * smoothstep(-5.0, -11.0, q_10.y)))), smoothstep(0.5, -0.5, (hood * sharp)));
        f_1 = _e191;
        float _e192 = in_bowl(q_10);
        float bowl = (_e192 * m_6);
        vec4 _e194 = f_1;
        vec4 _e211 = over(_e194, mix(vec3(0.12, 0.095, 0.07), vec3(1.0, 0.98, 0.86), min(_e10.z, 1.0)), smoothstep(0.5, -0.5, (bowl * sharp)));
        f_1 = _e211;
    }
    vec4 _e213 = lamp(1);
    vec2 lv = (p_39 - _e213.xy);
    if (FILM_HERE) {
        local_33 = (abs(lv.x) < (70.0 * _e213.w));
    } else {
        local_33 = false;
    }
    bool _e226 = local_33;
    if (_e226) {
        local_34 = (abs(lv.y) < 260.0);
    } else {
        local_34 = false;
    }
    bool _e234 = local_34;
    if (_e234) {
        vec4 _e236 = own(1);
        vec2 aim = _e236.xy;
        float k_7 = _e213.w;
        vec2 q_11 = (vec2(dot(lv, aim), dot(lv, vec2(-(aim.y), aim.x))) / vec2(k_7));
        float one_2 = (sharp * k_7);
        float on = min(_e213.z, 1.0);
        vec2 hold = (_e213.xy - ((aim * 25.2) * k_7));
        vec4 _e258 = own(1);
        float end = _e258.z;
        float way_2 = sign((end - _e213.y));
        float _e275 = rod(p_39, (hold + vec2(0.0, ((19.0 * k_7) * way_2))), vec2(hold.x, end), (1.7 * k_7), (2.3 * k_7));
        d_5 = _e275;
        float _e277 = d_5;
        float _e288 = rod(p_39, hold, (hold + vec2(0.0, ((20.0 * k_7) * way_2))), (3.0 * k_7), (3.0 * k_7));
        d_5 = min(_e277, _e288);
        vec3 _e291 = hue(1);
        vec3 lit_1 = (_e291 * on);
        float from_glass = length(max((abs((q_11 - vec2(2.0, 0.0))) - vec2(5.0, 14.0)), vec2(0.0)));
        vec3 within = ((iron * 1.6) + (lit_1 * (0.1 + (0.62 * exp((-(from_glass) / 9.0))))));
        vec4 _e318 = f_1;
        vec2 _e324 = seen(0.0, -15.5, -15.5);
        vec2 _e328 = seen(18.0, -20.5, -21.0);
        vec2 _e332 = seen(18.0, 20.5, -21.0);
        vec2 _e336 = seen(0.0, 15.5, -15.5);
        float _e337 = four(q_11, _e324, _e328, _e332, _e336);
        vec4 _e342 = over(_e318, (within * 0.85), smoothstep(0.5, -0.5, (_e337 * one_2)));
        f_1 = _e342;
        float y_2 = -(abs(q_11.y));
        vec4 _e346 = f_1;
        vec2 _e352 = seen(0.0, -15.5, 15.5);
        vec2 _e356 = seen(18.0, -21.0, 20.5);
        vec2 _e360 = seen(18.0, -21.0, -20.5);
        vec2 _e364 = seen(0.0, -15.5, -15.5);
        float _e365 = four(vec2(q_11.x, y_2), _e352, _e356, _e360, _e364);
        vec4 _e370 = over(_e346, within, smoothstep(0.5, -0.5, (_e365 * one_2)));
        f_1 = _e370;
        vec4 _e371 = f_1;
        vec2 _e382 = seen(18.0, -21.0, 20.5);
        vec2 _e386 = seen(18.0, -21.0, -20.5);
        float _e389 = rod(vec2(q_11.x, y_2), _e382, _e386, 0.55, 0.55);
        vec4 _e394 = over(_e371, ((iron * 1.8) + (lit_1 * 0.75)), smoothstep(0.5, -0.5, (_e389 * one_2)));
        f_1 = _e394;
        vec4 _e395 = f_1;
        float _e403 = d_5;
        vec4 _e408 = over(_e395, ((iron * 1.5) + vec3((0.05 * _e213.z))), smoothstep(0.5, -0.5, (_e403 * sharp)));
        f_1 = _e408;
        vec2 b_11 = (q_11 + vec2(5.22, 0.0));
        float _e421 = slab((b_11 + vec2(18.0, 0.0)), vec2(17.6, 15.5), 2.5);
        float _e430 = slab((b_11 + vec2(37.0, 0.0)), vec2(4.0, 9.0), 2.0);
        house = (min(_e421, _e430) * k_7);
        float _e434 = house;
        vec2 _e438 = seen(0.0, -16.5, 16.5);
        vec2 _e442 = seen(0.0, 16.5, 16.5);
        float _e445 = rod(q_11, _e438, _e442, 1.6, 1.6);
        house = min(_e434, (_e445 * k_7));
        float slots = ((smoothstep(0.55, 0.25, (abs((fract((b_11.x / 4.0)) - 0.5)) * 4.0)) * smoothstep(9.0, 8.0, abs(q_11.y))) * smoothstep(9.0, 8.0, abs((b_11.x + 20.0))));
        vec4 _e474 = f_1;
        float _e484 = house;
        float _e490 = house;
        vec4 _e495 = over(_e474, ((iron * (1.25 - (0.75 * slots))) + (vec3(0.15, 0.155, 0.17) * smoothstep(-2.2, -0.4, _e484))), smoothstep(0.5, -0.5, (_e490 * sharp)));
        f_1 = _e495;
        vec4 _e496 = f_1;
        vec4 _e518 = over(_e496, ((iron * 1.9) + vec3((0.05 * smoothstep(1.5, 3.2, (length((p_39 - hold)) / k_7))))), smoothstep(0.5, -0.5, ((length((p_39 - hold)) - (3.6 * k_7)) * sharp)));
        f_1 = _e518;
        vec4 _e519 = f_1;
        float _e529 = slab(q_11, vec2(6.12, 17.0), 0.8);
        vec4 _e534 = over(_e519, ((iron * 1.5) + (lit_1 * 0.16)), smoothstep(0.5, -0.5, (_e529 * one_2)));
        f_1 = _e534;
        float _e539 = slab(q_11, vec2(5.22, 14.5), 0.6);
        vec4 _e540 = f_1;
        vec4 _e566 = over(_e540, mix((vec3(0.1, 0.11, 0.13) + vec3((0.03 * sin((length((q_11 * vec2(2.7777777, 1.0))) * 1.6))))), vec3(0.97, 0.99, 1.0), on), smoothstep(0.5, -0.5, (_e539 * one_2)));
        f_1 = _e566;
        vec4 _e567 = f_1;
        vec2 _e581 = seen(0.0, -15.5, 16.0);
        vec2 _e585 = seen(3.0, -20.5, 34.0);
        vec2 _e589 = seen(3.0, 20.5, 34.0);
        vec2 _e593 = seen(0.0, 15.5, 16.0);
        float _e594 = four(q_11, _e581, _e585, _e589, _e593);
        vec4 _e599 = over(_e567, ((iron * 1.35) + ((lit_1 * 0.22) * smoothstep(-7.5, -5.0, q_11.x))), smoothstep(0.5, -0.5, (_e594 * one_2)));
        f_1 = _e599;
    }
    bool loop_init_9 = true;
    while(true) {
        if (!loop_init_9) {
            int _e934 = j_2;
            j_2 = (_e934 + 1);
        }
        loop_init_9 = false;
        int _e602 = j_2;
        if ((_e602 < 3)) {
            local_35 = BULBS_HERE;
        } else {
            local_35 = false;
        }
        bool _e609 = local_35;
        if (_e609) {
        } else {
            break;
        }
        {
            int _e611 = j_2;
            vec4 b_12 = _group_0_binding_0_fs[(132 + (_e611 * 2))];
            int _e619 = j_2;
            vec4 _e625 = _group_0_binding_0_fs[(133 + (_e619 * 2))];
            vec2 hook = _e625.xy;
            int _e628 = j_2;
            float k_8 = _group_0_binding_0_fs[(133 + (_e628 * 2))].z;
            if (!((b_12.w < 0.0))) {
                local_36 = (p_39.y < hook.y);
            } else {
                local_36 = true;
            }
            bool _e646 = local_36;
            if (!(_e646)) {
                local_37 = (p_39.y > (max(b_12.y, hook.y) + 40.0));
            } else {
                local_37 = true;
            }
            bool _e658 = local_37;
            if (!(_e658)) {
                local_38 = (p_39.x < (min(b_12.x, hook.x) - 24.0));
            } else {
                local_38 = true;
            }
            bool _e670 = local_38;
            if (!(_e670)) {
                local_39 = (p_39.x > (max(b_12.x, hook.x) + 24.0));
            } else {
                local_39 = true;
            }
            bool _e682 = local_39;
            if (_e682) {
                continue;
            }
            vec2 bv = (p_39 - b_12.xy);
            vec2 up = normalize((hook - b_12.xy));
            vec2 q_12 = (vec2(dot(bv, vec2(-(up.y), up.x)), dot(bv, up)) / vec2(k_8));
            vec4 _e698 = lamp(3);
            vec4 _e701 = own(3);
            vec4 _e705 = lamp(3);
            float _e710 = fall(length((p_39 - _e705.xy)), 90.0);
            vec3 _e713 = hue(3);
            vec3 near_4 = (((_e698.z * _e701.x) * _e710) * _e713);
            float _e722 = rod(p_39, (b_12.xy + ((up * 20.0) * k_8)), hook, 0.9, 0.9);
            vec4 _e723 = f_1;
            vec3 _e727 = hue(2);
            vec4 _e746 = over(_e723, (((iron * 1.7) + (((_e727 * 0.22) * b_12.z) * exp((-(length(bv)) / 60.0)))) + (0.45 * near_4)), smoothstep(0.5, -0.5, (_e722 * sharp)));
            f_1 = _e746;
            float _e755 = slab((q_12 - vec2(0.0, 17.0)), vec2(4.6, 6.0), 1.5);
            float cap = (_e755 * k_8);
            vec4 _e757 = f_1;
            vec3 _e761 = hue(2);
            vec4 _e781 = over(_e757, (((iron * 1.6) + ((_e761 * 0.2) * b_12.z)) + ((0.4 * near_4) * (1.0 - (0.1 * abs(q_12.x))))), smoothstep(0.5, -0.5, (cap * sharp)));
            f_1 = _e781;
            glass = ((length(vec2(q_12.x, (q_12.y - clamp(q_12.y, 0.0, 9.0)))) - mix(9.5, 4.2, smoothstep(0.0, 10.0, q_12.y))) * k_8);
            if ((b_12.w > 0.5)) {
                float wire = exp((-(length((q_12 / vec2(1.0, 0.7)))) / 4.0));
                vec4 _e813 = f_1;
                float _e832 = glass;
                vec4 _e837 = over(_e813, mix(vec3(0.12, 0.1, 0.09), (vec3(1.0, 0.8, 0.46) + (vec3(0.0, 0.18, 0.44) * wire)), min(b_12.z, 1.0)), smoothstep(0.5, -0.5, (_e832 * sharp)));
                f_1 = _e837;
            } else {
                int _e841 = j_2;
                float jag = ((5.2 + (5.0 * abs((fract(((q_12.x * 0.21) + (float(_e841) * 0.37))) - 0.5)))) - (1.6 * abs((fract((q_12.x * 0.53)) - 0.5))));
                float _e864 = glass;
                glass = max(_e864, (((jag - q_12.y) * k_8) * 0.7));
                float _e871 = glass;
                float rim_1 = smoothstep(-1.5, -0.2, _e871);
                vec4 _e875 = f_1;
                float _e892 = glass;
                vec4 _e901 = over(_e875, ((vec3(0.1, 0.1, 0.11) + (vec3(0.3, 0.31, 0.34) * rim_1)) + (near_4 * (0.3 + (0.7 * rim_1)))), (smoothstep(0.5, -0.5, (_e892 * sharp)) * mix(0.45, 0.95, rim_1)));
                f_1 = _e901;
                float _e910 = rod(q_12, vec2(-1.6, 11.0), vec2(-3.0, 1.0), 0.55, 0.4);
                float _e919 = rod(q_12, vec2(1.6, 11.0), vec2(2.4, 3.5), 0.55, 0.4);
                float wires = (min(_e910, _e919) * k_8);
                vec4 _e922 = f_1;
                vec4 _e932 = over(_e922, (vec3(0.34, 0.27, 0.22) + near_4), smoothstep(0.5, -0.5, (wires * sharp)));
                f_1 = _e932;
            }
        }
    }
    vec4 box_2 = _group_0_binding_0_fs[244];
    if (CRASH_HERE) {
        local_40 = all(greaterThan(p_39, (box_2.xy - vec2(10.0))));
    } else {
        local_40 = false;
    }
    bool _e949 = local_40;
    if (_e949) {
        local_41 = all(lessThan(p_39, (box_2.zw + vec2(10.0))));
    } else {
        local_41 = false;
    }
    bool _e959 = local_41;
    if (_e959) {
        bool loop_init_10 = true;
        while(true) {
            if (!loop_init_10) {
                int _e1179 = i_23;
                i_23 = (_e1179 + 1);
            }
            loop_init_10 = false;
            int _e962 = i_23;
            float _e966 = _group_0_binding_0_fs[245].x;
            if ((_e962 < int(_e966))) {
            } else {
                break;
            }
            {
                int _e970 = i_23;
                vec4 g_1 = _group_0_binding_0_fs[(144 + _e970)];
                vec2 w_7 = (p_39 - g_1.xy);
                if ((dot(w_7, w_7) > ((g_1.w * g_1.w) * 1.7))) {
                    continue;
                }
                int _e984 = i_23;
                float n_5 = float(_e984);
                vec2 cs = vec2(cos(g_1.z), sin(g_1.z));
                float tilt = cos(((g_1.z * 1.3) + (n_5 * 1.9)));
                vec2 q_13 = (vec2(((w_7.x * cs.x) + (w_7.y * cs.y)), (((w_7.y * cs.x) - (w_7.x * cs.y)) / max(abs(tilt), 0.22))) / vec2(max(g_1.w, 0.01)));
                vec2 a_16 = vec2(1.0, (0.25 * sin((n_5 * 2.4))));
                vec2 b_13 = vec2(-0.55, (0.4 + (0.35 * fract((n_5 * 0.618)))));
                vec2 c_15 = vec2((-0.45 - (0.4 * fract((n_5 * 0.377)))), -0.45);
                vec2 e0_ = (b_13 - a_16);
                vec2 e1_ = (c_15 - b_13);
                vec2 e2_ = (a_16 - c_15);
                float d_8 = (g_1.w * max((((e0_.y * (q_13.x - a_16.x)) - (e0_.x * (q_13.y - a_16.y))) / length(e0_)), max((((e1_.y * (q_13.x - b_13.x)) - (e1_.x * (q_13.y - b_13.y))) / length(e1_)), (((e2_.y * (q_13.x - c_15.x)) - (e2_.x * (q_13.y - c_15.y))) / length(e2_)))));
                vec3 _e1094 = hue(2);
                vec4 _e1096 = lamp(2);
                vec4 _e1100 = lamp(2);
                float _e1105 = fall(length((p_39 - _e1100.xy)), 150.0);
                vec3 from_bulb = ((_e1094 * _e1096.z) * _e1105);
                vec3 _e1108 = hue(3);
                vec4 _e1110 = lamp(3);
                vec4 _e1114 = lamp(3);
                float _e1119 = fall(length((p_39 - _e1114.xy)), 110.0);
                vec3 from_flash = ((_e1108 * _e1110.z) * _e1119);
                float glint = pow(abs(sin(((g_1.z * 1.7) + n_5))), 10.0);
                float across_3 = (0.5 + (0.5 * clamp(((q_13.x * 0.8) + (q_13.y * 0.9)), -1.0, 1.0)));
                float shade = (((0.34 + (0.5 * across_3)) + (0.3 * (1.0 - abs(tilt)))) + (1.3 * glint));
                float edge_3 = (smoothstep(-0.9, -0.2, d_8) * across_3);
                vec4 _e1160 = f_1;
                vec4 _e1177 = over(_e1160, (((vec3(0.09, 0.09, 0.1) + from_bulb) + from_flash) * (shade + (0.35 * edge_3))), (smoothstep(0.5, -0.5, (d_8 * sharp)) * 0.88));
                f_1 = _e1177;
            }
        }
    }
    vec4 _e1181 = f_1;
    return _e1181;
}

vec3 in_box(vec2 p_40, vec4 c_6, float r_4) {
    vec2 n_2 = vec2(0.0);
    vec2 half_3 = (c_6.zw * 0.5);
    vec2 v_14 = ((p_40 - c_6.xy) - half_3);
    vec2 q_14 = ((abs(v_14) - half_3) + vec2(r_4));
    float in_2 = ((r_4 - length(max(q_14, vec2(0.0)))) - min(max(q_14.x, q_14.y), 0.0));
    n_2 = ((q_14.x > q_14.y) ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
    if ((min(q_14.x, q_14.y) > 0.0)) {
        n_2 = (q_14 / vec2(max(length(q_14), 0.001)));
    }
    vec2 _e45 = n_2;
    return vec3((_e45 * mix(vec2(-1.0), vec2(1.0), greaterThan(v_14, vec2(0.0)))), in_2);
}

vec3 in_card(vec2 p_41, vec4 c_7) {
    vec3 _e3 = in_box(p_41, c_7, 10.0);
    return _e3;
}

float under_cards(vec2 p_42, vec2 from) {
    float a_12 = 0.0;
    int i_24 = 0;
    bool local_42 = false;
    bool local_43 = false;
    bool loop_init_11 = true;
    while(true) {
        if (!loop_init_11) {
            int _e49 = i_24;
            i_24 = (_e49 + 1);
        }
        loop_init_11 = false;
        int _e6 = i_24;
        if ((_e6 < 12)) {
        } else {
            break;
        }
        {
            int _e9 = i_24;
            vec4 _e10 = card_at(_e9);
            vec2 q_15 = (p_42 + (from * 22.0));
            if (!((_e10.w <= 0.0))) {
                local_42 = any(lessThan(q_15, (_e10.xy - vec2(30.0))));
            } else {
                local_42 = true;
            }
            bool _e27 = local_42;
            if (!(_e27)) {
                local_43 = any(greaterThan(q_15, ((_e10.xy + _e10.zw) + vec2(30.0))));
            } else {
                local_43 = true;
            }
            bool _e40 = local_43;
            if (_e40) {
                continue;
            }
            float _e41 = a_12;
            vec3 _e42 = in_card(q_15, _e10);
            a_12 = max(_e41, smoothstep(-26.0, 12.0, _e42.z));
        }
    }
    float _e51 = a_12;
    return _e51;
}

float gets_to(int i_25, vec2 v_2, float far_2, float k_1) {
    bool local_44 = false;
    vec4 _e4 = lamp(i_25);
    if (!((_e4.z <= 0.0))) {
        local_44 = (k_1 > 1000.0);
    } else {
        local_44 = true;
    }
    bool _e14 = local_44;
    if (_e14) {
        return 0.0;
    }
    vec4 _e22 = own(1);
    return ((_e4.z * smoothstep(1000.0, 600.0, k_1)) * ((i_25 == 1) ? mix(0.1, 1.25, smoothstep(-0.1, 0.8, (-(dot(v_2, _e22.xy)) / far_2))) : 1.0));
}

float halved(int i_26) {
    return ((i_26 == 0) ? 430.0 : 230.0);
}

vec3 far_light(vec2 px_2) {
    float _e9 = _group_0_binding_0_fs[0].y;
    return (vec3(0.028, 0.029, 0.04) * mix(1.15, 0.85, (px_2.y / _e9)));
}

vec3 over_face(vec2 px_3, vec4 box) {
    vec3 c_8 = vec3(0.0);
    int i_27 = 0;
    float _e5 = _group_0_binding_0_fs[1].z;
    vec2 p_45 = (px_3 / vec2(_e5));
    vec2 before = exp(((box.xy - p_45) / vec2(8.0)));
    vec2 after = exp((((p_45 - box.xy) - box.zw) / vec2(8.0)));
    vec3 _e22 = far_light(px_3);
    c_8 = (_e22 * 0.6);
    bool loop_init_12 = true;
    while(true) {
        if (!loop_init_12) {
            int _e99 = i_27;
            i_27 = (_e99 + 1);
        }
        loop_init_12 = false;
        int _e28 = i_27;
        if ((_e28 < 4)) {
        } else {
            break;
        }
        {
            int _e31 = i_27;
            vec4 _e32 = lamp(_e31);
            vec2 v_15 = (_e32.xy - p_45);
            float far_15 = max(length(v_15), 1.0);
            float k_9 = (far_15 / max(_e32.w, 0.9));
            int _e42 = i_27;
            float _e43 = gets_to(_e42, v_15, far_15, k_9);
            if ((_e43 <= 0.0)) {
                continue;
            }
            float round_1 = ((dot(max(-(v_15), vec2(0.0)), before) + dot(max(v_15, vec2(0.0)), after)) / sqrt(((far_15 * far_15) + 900.0)));
            float _e76 = fall(v_15.y, (170.0 * _e32.w));
            float drawn = (exp(((-(v_15.x) * v_15.x) / ((2300.0 * _e32.w) * _e32.w))) * _e76);
            vec3 _e78 = c_8;
            int _e79 = i_27;
            vec3 _e80 = hue(_e79);
            int _e84 = i_27;
            float _e85 = halved(_e84);
            float _e86 = fall(k_9, _e85);
            float _e92 = fall(k_9, 170.0);
            c_8 = (_e78 + ((_e80 * _e43) * ((((0.34 * round_1) * _e86) + (0.13 * drawn)) + (0.1 * _e92))));
        }
    }
    vec3 _e101 = c_8;
    return _e101;
}

vec3 on_line(vec2 p_43, vec3 edge) {
    vec3 c_9 = vec3(0.0);
    int i_28 = 0;
    float line_2 = clamp((1.7 - edge.z), 0.0, 1.0);
    if ((line_2 <= 0.0)) {
        vec3 _e13 = c_9;
        return _e13;
    }
    bool loop_init_13 = true;
    while(true) {
        if (!loop_init_13) {
            int _e55 = i_28;
            i_28 = (_e55 + 1);
        }
        loop_init_13 = false;
        int _e16 = i_28;
        if ((_e16 < 4)) {
        } else {
            break;
        }
        {
            int _e19 = i_28;
            vec4 _e20 = lamp(_e19);
            vec2 v_16 = (_e20.xy - p_43);
            float far_16 = max(length(v_16), 1.0);
            float k_10 = (far_16 / max(_e20.w, 0.9));
            vec3 _e30 = c_9;
            int _e31 = i_28;
            vec3 _e32 = hue(_e31);
            int _e33 = i_28;
            float _e34 = gets_to(_e33, v_16, far_16, k_10);
            int _e49 = i_28;
            float _e50 = halved(_e49);
            float _e51 = fall(k_10, _e50);
            c_9 = (_e30 + (((((_e32 * _e34) * 1.7) * max((dot(edge.xy, v_16) / sqrt(((far_16 * far_16) + 900.0))), 0.0)) * line_2) * _e51));
        }
    }
    vec3 _e57 = c_9;
    return _e57;
}

vec4 laid(vec2 px_4, vec3 light) {
    vec3 c_10 = vec3(0.0);
    c_10 = min(light, vec3(0.95));
    float _e7 = c_10.x;
    float _e9 = c_10.y;
    float _e11 = c_10.z;
    float a_17 = max(_e7, max(_e9, _e11));
    if ((a_17 < 0.002)) {
        return vec4(0.0);
    }
    vec3 _e18 = c_10;
    float _e19 = hash12_(px_4);
    c_10 = max((_e18 + vec3(((_e19 - 0.5) / 255.0))), vec3(0.0));
    vec3 _e29 = c_10;
    float _e31 = c_10.x;
    float _e33 = c_10.y;
    float _e35 = c_10.z;
    return vec4(_e29, max(a_17, max(_e31, max(_e33, _e35))));
}

float by_neon(vec2 p_44, vec3 edge_1) {
    bool local_45 = false;
    float much_2 = 0.0;
    float turned = 0.0;
    int n_3 = 0;
    vec4 t_6 = _group_0_binding_0_fs[3];
    float dx_1 = (t_6.x - p_44.x);
    float far_17 = length(vec2(dx_1, max(max((t_6.y - p_44.y), (p_44.y - t_6.z)), 0.0)));
    if (!((t_6.x <= 0.0))) {
        local_45 = (far_17 >= 285.0);
    } else {
        local_45 = true;
    }
    bool _e28 = local_45;
    if (_e28) {
        return 0.0;
    }
    float _e31 = fall(far_17, 76.0);
    much_2 = (0.25 * _e31);
    if ((edge_1.z < 26.0)) {
        bool loop_init_14 = true;
        while(true) {
            if (!loop_init_14) {
                int _e74 = n_3;
                n_3 = (_e74 + 1);
            }
            loop_init_14 = false;
            int _e42 = n_3;
            if ((_e42 < 5)) {
            } else {
                break;
            }
            {
                int _e47 = n_3;
                float ty = (mix(t_6.y, t_6.z, ((float(_e47) + 0.5) / 5.0)) - p_44.y);
                float d_9 = length(vec2(dx_1, ty));
                float _e58 = turned;
                float _e68 = fall(d_9, 110.0);
                turned = (_e58 + ((max((((edge_1.x * dx_1) + (edge_1.y * ty)) / d_9), 0.0) * _e68) / 5.0));
            }
        }
        float _e76 = much_2;
        float _e77 = turned;
        much_2 = (_e76 + (_e77 * ((2.8 * clamp((1.6 - edge_1.z), 0.0, 1.0)) + (0.75 * exp((-(edge_1.z) / 7.0))))));
    }
    float _e96 = much_2;
    return min(((_e96 * (1.0 - smoothstep(180.0, 285.0, far_17))) * t_6.w), 0.95);
}

vec4 all_on(int card_1, vec2 px_5, vec3 edge_2, vec3 face) {
    vec4 c_11 = vec4(0.0);
    float _e7 = _group_0_binding_0_fs[1].z;
    vec2 p_46 = (px_5 / vec2(_e7));
    if ((card_1 < 12)) {
        vec3 _e15 = on_line(p_46, edge_2);
        vec4 _e17 = laid(px_5, (face + _e15));
        c_11 = _e17;
    }
    float _e18 = by_neon(p_46, edge_2);
    vec4 _e22 = c_11;
    return (vec4((GAS * _e18), _e18) + (_e22 * (1.0 - _e18)));
}

vec3 edge_of(int card_2, vec2 px_6) {
    float _e5 = _group_0_binding_0_fs[1].z;
    vec4 _e8 = card_at(card_2);
    vec3 _e14 = in_box((px_6 / vec2(_e5)), _e8, ((card_2 < 12) ? 10.0 : 8.0));
    return _e14;
}

void main() {
    vec4 at = gl_FragCoord;
    int i_2 = 0;
    bool local = false;
    vec2 px_8 = ((at.xy - vec2(1.0)) * LESS);
    float _e10 = _group_0_binding_0_fs[1].z;
    vec2 g_2 = (px_8 / vec2(_e10));
    float _e17 = _group_0_binding_0_fs[1].z;
    float deep_2 = (4.0 + (8.0 / _e17));
    bool loop_init_15 = true;
    while(true) {
        if (!loop_init_15) {
            int _e64 = i_2;
            i_2 = (_e64 + 1);
        }
        loop_init_15 = false;
        int _e23 = i_2;
        if ((_e23 < 12)) {
        } else {
            break;
        }
        {
            int _e26 = i_2;
            vec4 _e27 = card_at(_e26);
            if (all(greaterThan(g_2, (_e27.xy + vec2(deep_2))))) {
                local = all(lessThan(g_2, ((_e27.xy + _e27.zw) - vec2(deep_2))));
            } else {
                local = false;
            }
            bool _e43 = local;
            if (_e43) {
                vec3 _e59 = over_face(px_8, _e27);
                Rough _tmp_return = Rough(vec4(9.0, 0.0, 0.0, 0.0), vec4(0.0, 0.0, 0.0, 900.0), vec4(0.0, 0.0, 0.0, 900.0), vec4(_e59, 0.0));
                _fs2p_location0 = _tmp_return.pool;
                _fs2p_location1 = _tmp_return.light;
                _fs2p_location2 = _tmp_return.shine;
                _fs2p_location3 = _tmp_return.air;
                return;
            }
        }
    }
    vec2 _e66 = in_pools(px_8);
    vec3 _e67 = pools(_e66);
    vec3 pool = (_e67 - vec3(1.0, 0.0, 0.0));
    lit(g_2);
    float _e73 = mist(g_2);
    float _e76 = bright;
    vec2 _e78 = side_1;
    float _e79 = liquid(g_2);
    vec3 _e82 = shine;
    float _e83 = button(g_2);
    vec4 _e85 = airs(g_2);
    Rough _tmp_return = Rough(vec4(pool, _e73), vec4(_e76, _e78, _e79), vec4(_e82, _e83), _e85);
    _fs2p_location0 = _tmp_return.pool;
    _fs2p_location1 = _tmp_return.light;
    _fs2p_location2 = _tmp_return.shine;
    _fs2p_location3 = _tmp_return.air;
    return;
}

