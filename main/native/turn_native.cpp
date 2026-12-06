#include "gdextension_interface.h"
#include <stdint.h>
#include <stddef.h>
#include <math.h>
#include <string.h>

#if defined(_WIN32)
#define TURN_EXPORT __declspec(dllexport)
#else
#define TURN_EXPORT __attribute__((visibility("default")))
#endif

struct TurnPlacementTag {};
inline void *operator new(size_t, void *p, TurnPlacementTag) noexcept { return p; }
inline void operator delete(void *, void *, TurnPlacementTag) noexcept {}

namespace {

constexpr float kU = 1.0f / 0.547f;
constexpr float kInvU = 0.547f;
constexpr float kPi = 3.14159265358979323846f;
constexpr float kMinGapM = 4.5f;
constexpr float kCarPlayerHeadroomM = 4.0f;
constexpr float kMaxDodgeLatM = 4.5f;
constexpr float kMinDodgeYM = -10.0f;
constexpr float kMaxDodgeYM = 24.0f;
constexpr int kMaxAvoidsPerCar = 3;
constexpr int kHashSize = 2048;
constexpr int kHashMask = 2047;
constexpr float kObsCellM = 40.0f;
constexpr float kFutT0 = 0.45f;
constexpr float kFutT1 = 1.05f;
constexpr float kFutT2 = 1.80f;

struct Vec2f {
	float x, y;
};
struct Vec3f {
	float x, y, z;
};
struct Vec4f {
	float x, y, z, w;
};

struct OpaqueBytes16 {
	alignas(8) uint8_t data[16];
};
struct OpaqueBytes8 {
	alignas(8) uint8_t data[8];
};

static struct ApiTable {
	GDExtensionClassLibraryPtr library = nullptr;
	GDExtensionInterfaceMemAlloc2 mem_alloc2 = nullptr;
	GDExtensionInterfaceMemRealloc2 mem_realloc2 = nullptr;
	GDExtensionInterfaceMemFree2 mem_free2 = nullptr;
	GDExtensionInterfaceStringNameNewWithLatin1Chars sn_new_latin1 = nullptr;
	GDExtensionInterfaceVariantGetType variant_get_type = nullptr;
	GDExtensionInterfaceVariantDestroy variant_destroy = nullptr;
	GDExtensionInterfaceGetVariantFromTypeConstructor get_var_from_type = nullptr;
	GDExtensionInterfaceGetVariantToTypeConstructor get_type_from_var = nullptr;
	GDExtensionInterfaceGetVariantGetInternalPtrFunc get_internal_ptr = nullptr;
	GDExtensionInterfaceVariantGetPtrConstructor get_ptr_ctor = nullptr;
	GDExtensionInterfaceVariantGetPtrDestructor get_ptr_dtor = nullptr;
	GDExtensionInterfaceVariantGetPtrBuiltinMethod get_builtin_method = nullptr;

	GDExtensionInterfacePackedByteArrayOperatorIndex p_u8_idx = nullptr;
	GDExtensionInterfacePackedByteArrayOperatorIndexConst p_u8_idx_c = nullptr;
	GDExtensionInterfacePackedInt32ArrayOperatorIndex p_i32_idx = nullptr;
	GDExtensionInterfacePackedInt32ArrayOperatorIndexConst p_i32_idx_c = nullptr;
	GDExtensionInterfacePackedFloat32ArrayOperatorIndex p_f32_idx = nullptr;
	GDExtensionInterfacePackedFloat32ArrayOperatorIndexConst p_f32_idx_c = nullptr;
	GDExtensionInterfacePackedVector3ArrayOperatorIndexConst p_v3_idx_c = nullptr;

	GDExtensionInterfaceClassdbConstructObject3 construct_obj3 = nullptr;
	GDExtensionInterfaceObjectSetInstance obj_set_inst = nullptr;
	GDExtensionInterfaceClassdbRegisterExtensionClass6 reg_class6 = nullptr;
	GDExtensionInterfaceClassdbUnregisterExtensionClass unreg_class = nullptr;
	GDExtensionInterfaceClassdbRegisterExtensionClassMethod reg_method = nullptr;

	// Cached type constructors / destructors / methods
	GDExtensionPtrConstructor ctor_u8 = nullptr;
	GDExtensionPtrDestructor dtor_u8 = nullptr;
	GDExtensionPtrBuiltInMethod size_u8 = nullptr;
	GDExtensionPtrBuiltInMethod resize_u8 = nullptr;

	GDExtensionPtrConstructor ctor_i32 = nullptr;
	GDExtensionPtrDestructor dtor_i32 = nullptr;
	GDExtensionPtrBuiltInMethod size_i32 = nullptr;
	GDExtensionPtrBuiltInMethod resize_i32 = nullptr;

	GDExtensionPtrConstructor ctor_f32 = nullptr;
	GDExtensionPtrDestructor dtor_f32 = nullptr;
	GDExtensionPtrBuiltInMethod size_f32 = nullptr;
	GDExtensionPtrBuiltInMethod resize_f32 = nullptr;

	GDExtensionPtrBuiltInMethod size_v3 = nullptr;

	GDExtensionVariantFromTypeConstructorFunc var_from_bool = nullptr;
	GDExtensionVariantFromTypeConstructorFunc var_from_int = nullptr;
	GDExtensionVariantFromTypeConstructorFunc var_from_float = nullptr;
	GDExtensionVariantFromTypeConstructorFunc var_from_v3 = nullptr;
	GDExtensionVariantFromTypeConstructorFunc var_from_v4 = nullptr;
	GDExtensionVariantFromTypeConstructorFunc var_from_u8 = nullptr;
	GDExtensionVariantFromTypeConstructorFunc var_from_i32 = nullptr;
	GDExtensionVariantFromTypeConstructorFunc var_from_f32 = nullptr;
	GDExtensionTypeFromVariantConstructorFunc to_u8 = nullptr;
	GDExtensionTypeFromVariantConstructorFunc to_i32 = nullptr;
	GDExtensionTypeFromVariantConstructorFunc to_f32 = nullptr;

	GDExtensionVariantGetInternalPtrFunc ptr_bool = nullptr;
	GDExtensionVariantGetInternalPtrFunc ptr_int = nullptr;
	GDExtensionVariantGetInternalPtrFunc ptr_float = nullptr;
	GDExtensionVariantGetInternalPtrFunc ptr_v3 = nullptr;
	GDExtensionVariantGetInternalPtrFunc ptr_u8 = nullptr;
	GDExtensionVariantGetInternalPtrFunc ptr_i32 = nullptr;
	GDExtensionVariantGetInternalPtrFunc ptr_f32 = nullptr;
	GDExtensionVariantGetInternalPtrFunc ptr_v3arr = nullptr;

	OpaqueBytes8 sn_RefCounted{};
	OpaqueBytes8 sn_TurnNative{};
} g_api;

template <typename T>
static inline T turn_min(T a, T b) { return a < b ? a : b; }
template <typename T>
static inline T turn_max(T a, T b) { return a > b ? a : b; }
template <typename T, size_t N>
static inline void turn_fill_arr(T (&arr)[N], const T &val) {
	for (size_t i = 0; i < N; ++i) arr[i] = val;
}

template <typename T>
class TurnVec {
	T *ptr_ = nullptr;
	size_t sz_ = 0;
	size_t cap_ = 0;

	static T *raw_alloc(size_t n) {
		if (n == 0) return nullptr;
		return static_cast<T *>(g_api.mem_alloc2(n * sizeof(T), 0));
	}
	static void raw_free(T *p) {
		if (p) g_api.mem_free2(p, 0);
	}

public:
	TurnVec() = default;
	explicit TurnVec(size_t n) { resize(n); }
	TurnVec(size_t n, const T &val) { assign(n, val); }
	TurnVec(const TurnVec &o) {
		if (o.sz_ > 0) {
			ptr_ = raw_alloc(o.sz_);
			sz_ = cap_ = o.sz_;
			for (size_t i = 0; i < sz_; ++i) new (ptr_ + i, TurnPlacementTag{}) T(o.ptr_[i]);
		}
	}
	TurnVec(TurnVec &&o) noexcept : ptr_(o.ptr_), sz_(o.sz_), cap_(o.cap_) {
		o.ptr_ = nullptr; o.sz_ = 0; o.cap_ = 0;
	}
	TurnVec &operator=(const TurnVec &o) {
		if (this == &o) return *this;
		clear();
		reserve(o.sz_);
		for (size_t i = 0; i < o.sz_; ++i) new (ptr_ + i, TurnPlacementTag{}) T(o.ptr_[i]);
		sz_ = o.sz_;
		return *this;
	}
	TurnVec &operator=(TurnVec &&o) noexcept {
		if (this == &o) return *this;
		clear();
		raw_free(ptr_);
		ptr_ = o.ptr_; sz_ = o.sz_; cap_ = o.cap_;
		o.ptr_ = nullptr; o.sz_ = 0; o.cap_ = 0;
		return *this;
	}
	~TurnVec() {
		clear();
		raw_free(ptr_);
	}
	size_t size() const { return sz_; }
	bool empty() const { return sz_ == 0; }
	T *data() { return ptr_; }
	const T *data() const { return ptr_; }
	T *begin() { return ptr_; }
	T *end() { return ptr_ + sz_; }
	const T *begin() const { return ptr_; }
	const T *end() const { return ptr_ + sz_; }
	T &operator[](size_t i) { return ptr_[i]; }
	const T &operator[](size_t i) const { return ptr_[i]; }

	void clear() {
		for (size_t i = 0; i < sz_; ++i) ptr_[i].~T();
		sz_ = 0;
	}
	void reserve(size_t ncap) {
		if (ncap <= cap_) return;
		T *np = raw_alloc(ncap);
		for (size_t i = 0; i < sz_; ++i) {
			new (np + i, TurnPlacementTag{}) T(static_cast<T &&>(ptr_[i]));
			ptr_[i].~T();
		}
		raw_free(ptr_);
		ptr_ = np;
		cap_ = ncap;
	}
	void resize(size_t n) {
		if (n < sz_) {
			for (size_t i = n; i < sz_; ++i) ptr_[i].~T();
			sz_ = n;
		} else if (n > sz_) {
			reserve(n);
			for (size_t i = sz_; i < n; ++i) new (ptr_ + i, TurnPlacementTag{}) T();
			sz_ = n;
		}
	}
	void assign(size_t n, const T &val) {
		clear();
		reserve(n);
		for (size_t i = 0; i < n; ++i) new (ptr_ + i, TurnPlacementTag{}) T(val);
		sz_ = n;
	}
	void assign(const T *first, const T *last) {
		size_t n = (last > first) ? static_cast<size_t>(last - first) : 0;
		clear();
		reserve(n);
		for (size_t i = 0; i < n; ++i) new (ptr_ + i, TurnPlacementTag{}) T(first[i]);
		sz_ = n;
	}
	T *erase(T *pos) {
		if (pos < ptr_ || pos >= ptr_ + sz_) return ptr_ + sz_;
		size_t idx = static_cast<size_t>(pos - ptr_);
		for (size_t i = idx; i + 1 < sz_; ++i) ptr_[i] = static_cast<T &&>(ptr_[i + 1]);
		ptr_[sz_ - 1].~T();
		--sz_;
		return ptr_ + idx;
	}
	void push_back(const T &val) {
		if (sz_ == cap_) reserve(cap_ == 0 ? 8 : cap_ * 2);
		new (ptr_ + sz_, TurnPlacementTag{}) T(val);
		++sz_;
	}
	void push_back(T &&val) {
		if (sz_ == cap_) reserve(cap_ == 0 ? 8 : cap_ * 2);
		new (ptr_ + sz_, TurnPlacementTag{}) T(static_cast<T &&>(val));
		++sz_;
	}
};

struct GdByteArray {
	OpaqueBytes16 raw{};
	GdByteArray() { g_api.ctor_u8(&raw, nullptr); }
	~GdByteArray() { g_api.dtor_u8(&raw); }
	GdByteArray(const GdByteArray &) = delete;
	GdByteArray &operator=(const GdByteArray &) = delete;

	int64_t size() const {
		int64_t r = 0;
		g_api.size_u8(const_cast<OpaqueBytes16 *>(&raw), nullptr, &r, 0);
		return r;
	}
	void resize(int64_t n) {
		int64_t r = 0;
		const void *args[1] = { &n };
		g_api.resize_u8(&raw, args, &r, 1);
	}
	uint8_t *write_ptr() {
		return size() > 0 ? g_api.p_u8_idx(&raw, 0) : nullptr;
	}
};

struct GdInt32Array {
	OpaqueBytes16 raw{};
	GdInt32Array() { g_api.ctor_i32(&raw, nullptr); }
	~GdInt32Array() { g_api.dtor_i32(&raw); }
	GdInt32Array(const GdInt32Array &) = delete;
	GdInt32Array &operator=(const GdInt32Array &) = delete;

	int64_t size() const {
		int64_t r = 0;
		g_api.size_i32(const_cast<OpaqueBytes16 *>(&raw), nullptr, &r, 0);
		return r;
	}
	void resize(int64_t n) {
		int64_t r = 0;
		const void *args[1] = { &n };
		g_api.resize_i32(&raw, args, &r, 1);
	}
	int32_t *write_ptr() {
		return size() > 0 ? g_api.p_i32_idx(&raw, 0) : nullptr;
	}
};

struct GdFloat32Array {
	OpaqueBytes16 raw{};
	GdFloat32Array() { g_api.ctor_f32(&raw, nullptr); }
	~GdFloat32Array() { g_api.dtor_f32(&raw); }
	GdFloat32Array(const GdFloat32Array &) = delete;
	GdFloat32Array &operator=(const GdFloat32Array &) = delete;

	int64_t size() const {
		int64_t r = 0;
		g_api.size_f32(const_cast<OpaqueBytes16 *>(&raw), nullptr, &r, 0);
		return r;
	}
	void resize(int64_t n) {
		int64_t r = 0;
		const void *args[1] = { &n };
		g_api.resize_f32(&raw, args, &r, 1);
	}
	float *write_ptr() {
		return size() > 0 ? g_api.p_f32_idx(&raw, 0) : nullptr;
	}
};

struct VarViewScope {
	OpaqueBytes16 u8_raw[6]{};
	bool u8_live[6]{};
	int u8_cnt = 0;

	OpaqueBytes16 i32_raw[6]{};
	bool i32_live[6]{};
	int i32_cnt = 0;

	OpaqueBytes16 f32_raw[18]{};
	bool f32_live[18]{};
	int f32_cnt = 0;

	~VarViewScope() {
		for (int i = 0; i < u8_cnt; ++i) if (u8_live[i]) g_api.dtor_u8(&u8_raw[i]);
		for (int i = 0; i < i32_cnt; ++i) if (i32_live[i]) g_api.dtor_i32(&i32_raw[i]);
		for (int i = 0; i < f32_cnt; ++i) if (f32_live[i]) g_api.dtor_f32(&f32_raw[i]);
	}

	const uint8_t *u8(GDExtensionConstVariantPtr v, int64_t &n) {
		n = 0;
		if (!v || u8_cnt >= 6 || g_api.variant_get_type(v) != GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY) return nullptr;
		int k = u8_cnt++;
		g_api.to_u8(&u8_raw[k], const_cast<void *>(v));
		u8_live[k] = true;
		g_api.size_u8(&u8_raw[k], nullptr, &n, 0);
		return n > 0 ? g_api.p_u8_idx_c(&u8_raw[k], 0) : nullptr;
	}

	const int32_t *i32(GDExtensionConstVariantPtr v, int64_t &n) {
		n = 0;
		if (!v || i32_cnt >= 6 || g_api.variant_get_type(v) != GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY) return nullptr;
		int k = i32_cnt++;
		g_api.to_i32(&i32_raw[k], const_cast<void *>(v));
		i32_live[k] = true;
		g_api.size_i32(&i32_raw[k], nullptr, &n, 0);
		return n > 0 ? g_api.p_i32_idx_c(&i32_raw[k], 0) : nullptr;
	}

	const float *f32(GDExtensionConstVariantPtr v, int64_t &n) {
		n = 0;
		if (!v || f32_cnt >= 18 || g_api.variant_get_type(v) != GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY) return nullptr;
		int k = f32_cnt++;
		g_api.to_f32(&f32_raw[k], const_cast<void *>(v));
		f32_live[k] = true;
		g_api.size_f32(&f32_raw[k], nullptr, &n, 0);
		return n > 0 ? g_api.p_f32_idx_c(&f32_raw[k], 0) : nullptr;
	}
	const Vec3f *v3(GDExtensionConstVariantPtr v, int64_t &n) {
		n = 0;
		if (!v || g_api.variant_get_type(v) != GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR3_ARRAY) return nullptr;
		void *ptr = g_api.ptr_v3arr(const_cast<void *>(v));
		if (!ptr) return nullptr;
		g_api.size_v3(ptr, nullptr, &n, 0);
		return n > 0 ? reinterpret_cast<const Vec3f *>(g_api.p_v3_idx_c(ptr, 0)) : nullptr;
	}
};

// Math helpers
static inline float clampf_c(float v, float lo, float hi) {
	return v < lo ? lo : (v > hi ? hi : v);
}
static inline int clampi_c(int v, int lo, int hi) {
	return v < lo ? lo : (v > hi ? hi : v);
}
static inline float fposmod_c(float x, float y) {
	if (y <= 1e-6f) return 0.0f;
	float r = fmodf(x, y);
	if (r < 0.0f) r += y;
	if (r >= y) r = 0.0f;
	return r;
}
static inline float move_toward_c(float from, float to, float delta) {
	float diff = to - from;
	if (fabsf(diff) <= delta) return to;
	return from + (diff > 0.0f ? delta : -delta);
}
static inline Vec2f step_dodge_axis_c(float val, float vel, float target, float max_v, float accel, float dt) {
	float err = target - val;
	if (fabsf(err) < 0.002f && fabsf(vel) < 0.05f) {
		return { target, 0.0f };
	}
	float stop_spd = sqrtf(2.0f * accel * fabsf(err));
	float dt_s = turn_max(dt, 0.001f);
	float des_mag = turn_min(max_v, turn_min(stop_spd, fabsf(err) / dt_s));
	float des_v = (err >= 0.0f ? 1.0f : -1.0f) * des_mag;
	float next_vel = move_toward_c(vel, des_v, accel * dt);
	float next_val = val + next_vel * dt;
	if ((err > 0.0f && next_val > target) || (err < 0.0f && next_val < target)) {
		next_val = target;
		next_vel = 0.0f;
	}
	return { next_val, next_vel };
}

static inline bool obb_overlaps_xz(
		float pax, float paz, float axx, float axz, float azx, float azz, float hax, float haz,
		float pbx, float pbz, float bxx, float bxz, float bzx, float bzz, float hbx, float hbz,
		float margin_m) {
	float dx = pax - pbx;
	float dz = paz - pbz;
	float half_m = margin_m * 0.5f;
	float ea_x = hax + half_m;
	float ea_z = haz + half_m;
	float eb_x = hbx + half_m;
	float eb_z = hbz + half_m;
	if (fabsf(dx * axx + dz * axz) >= ea_x + fabsf(bxx * axx + bxz * axz) * eb_x + fabsf(bzx * axx + bzz * axz) * eb_z) return false;
	if (fabsf(dx * azx + dz * azz) >= ea_z + fabsf(bxx * azx + bxz * azz) * eb_x + fabsf(bzx * azx + bzz * azz) * eb_z) return false;
	if (fabsf(dx * bxx + dz * bxz) >= eb_x + fabsf(axx * bxx + axz * bxz) * ea_x + fabsf(azx * bxx + azz * bxz) * ea_z) return false;
	if (fabsf(dx * bzx + dz * bzz) >= eb_z + fabsf(axx * bzx + axz * bzz) * ea_x + fabsf(azx * bzx + azz * bzz) * ea_z) return false;
	return true;
}

static inline float seg_seg_dist_sq_c(Vec3f p1, Vec3f q1, Vec3f p2, Vec3f q2, Vec3f *out_c0 = nullptr) {
	Vec3f d1{ q1.x - p1.x, q1.y - p1.y, q1.z - p1.z };
	Vec3f d2{ q2.x - p2.x, q2.y - p2.y, q2.z - p2.z };
	Vec3f r{ p1.x - p2.x, p1.y - p2.y, p1.z - p2.z };
	float a = d1.x * d1.x + d1.y * d1.y + d1.z * d1.z;
	float e = d2.x * d2.x + d2.y * d2.y + d2.z * d2.z;
	float f = d2.x * r.x + d2.y * r.y + d2.z * r.z;
	float s = 0.0f, t = 0.0f;
	if (a <= 1e-6f && e <= 1e-6f) {
		if (out_c0) *out_c0 = p1;
		return r.x * r.x + r.y * r.y + r.z * r.z;
	}
	if (a <= 1e-6f) {
		t = clampf_c(f / e, 0.0f, 1.0f);
	} else {
		float c = d1.x * r.x + d1.y * r.y + d1.z * r.z;
		if (e <= 1e-6f) {
			s = clampf_c(-c / a, 0.0f, 1.0f);
		} else {
			float b = d1.x * d2.x + d1.y * d2.y + d1.z * d2.z;
			float denom = a * e - b * b;
			s = denom > 1e-6f ? clampf_c((b * f - c * e) / denom, 0.0f, 1.0f) : 0.0f;
			t = (b * s + f) / e;
			if (t < 0.0f) {
				t = 0.0f;
				s = clampf_c(-c / a, 0.0f, 1.0f);
			} else if (t > 1.0f) {
				t = 1.0f;
				s = clampf_c((b - c) / a, 0.0f, 1.0f);
			}
		}
	}
	Vec3f c0{ p1.x + d1.x * s, p1.y + d1.y * s, p1.z + d1.z * s };
	Vec3f c1{ p2.x + d2.x * t, p2.y + d2.y * t, p2.z + d2.z * t };
	if (out_c0) *out_c0 = c0;
	float dx = c0.x - c1.x, dy = c0.y - c1.y, dz = c0.z - c1.z;
	return dx * dx + dy * dy + dz * dz;
}

static inline bool sphere_in_frustum(float cx, float cy, float cz, float rad, const float *planes, int n_planes) {
	for (int p = 0; p < n_planes; ++p) {
		const float *pl = planes + p * 4;
		if (pl[0] * cx + pl[1] * cy + pl[2] * cz - pl[3] > rad) {
			return false;
		}
	}
	return true;
}

// ============================================================================
// TurnNative C++ Instance
// ============================================================================

static constexpr Vec2f kDodgeCands[14] = {
	{ 4.2f, 0.0f }, { -4.2f, 0.0f },
	{ 0.0f, 9.6f }, { 0.0f, 11.4f }, { 0.0f, 13.4f },
	{ 0.0f, -9.6f },
	{ 3.2f, 9.6f }, { -3.2f, 9.6f },
	{ 3.6f, 11.4f }, { -3.6f, 11.4f },
	{ 4.2f, 13.4f }, { -4.2f, 13.4f },
	{ 3.2f, -9.6f }, { -3.2f, -9.6f },
};

class TurnNative {
public:
	// ---- Flow path LUTs ----
	TurnVec<Vec3f> f_pos, f_tan, l_pos, l_tan;
	TurnVec<float> f_curv, f_min_c70, f_max_c70, l_curv, l_min_c70, l_max_c70;
	TurnVec<uint8_t> f_pinch, f_merge, l_pinch, l_merge;
	float f_len = 2696.0f, l_len = 4893.0f, loop_handoff_s = 0.0f;
	int f_count = 0, l_count = 0;

	// ---- Static obstacle spatial hash (64x64 hash buckets) ----
	struct ObsBox {
		float cx, cz, hx, hz, y0, y1;
	};
	TurnVec<ObsBox> obs_boxes;
	static constexpr int kObsHashSize = 1024;
	static constexpr int kObsHashMask = 1023;
	struct ObsCellEntry {
		int gx, gz, oi, next;
	};
	int obs_head[kObsHashSize];
	TurnVec<ObsCellEntry> obs_entries;

	// ---- Flow cars static & dynamic SoA ----
	int n_cars = 0;
	int n_lanes = 5;
	TurnVec<int> target_feeder_counts;
	TurnVec<TurnVec<int>> feeder_lanes;
	TurnVec<TurnVec<int>> loop_lanes;

	TurnVec<float> car_hx, car_hz, car_hy, car_rad, car_des_spd, car_lat, car_yoff, car_dir, car_bob_ph;
	TurnVec<int> car_kind_idx, car_lane;
	TurnVec<float> car_paint_r, car_paint_g, car_paint_b;
	TurnVec<float> light_f_sx, light_r_sx, light_s_sz, light_f_lz, light_r_lz, light_s_lx;
	TurnVec<float> light_cols; // 12 floats per car (4 * rgb)

	// Dynamic state
	TurnVec<float> car_s, car_spd, car_lane_off, car_lane_off_t;
	TurnVec<float> car_dlat, car_dlat_t, car_dlat_v, car_dy, car_dy_t, car_dy_v, car_dhold;
	TurnVec<float> car_av_t, car_av_dur, car_av_lat, car_av_y, car_av_cd;
	TurnVec<int> car_av_cnt;
	TurnVec<uint8_t> car_av_act, car_dodge_used, car_is_loop, car_vis, car_tele;
	TurnVec<uint8_t> car_in_pinch, car_in_merge, car_is_dodging, car_close_ahead, car_special;

	TurnVec<float> car_px, car_py, car_pz, car_rxx, car_rxz, car_rzx, car_rzz;
	TurnVec<float> prev_vx, prev_vz;
	TurnVec<uint8_t> had_prev_v;
	TurnVec<int> car_cx, car_cz, car_h, hash_next;
	int hash_head[kHashSize];
	uint8_t cell_has_special[kHashSize];

	int step_tick = 0;
	int collision_count = 0;
	float main_max_accel_mps2 = 0.0f;
	float flow_near_d2 = 88.0f * 88.0f;
	float flow_light_d2 = 520.0f * 520.0f;

	TurnVec<int> fut_stamp;
	TurnVec<float> fut_px, fut_py, fut_pz, fut_rxx, fut_rxz, fut_rzx, fut_rzz;

	// External non-flow cars
	int ext_n = 0;
	TurnVec<float> ext_data; // 13 floats per ext car

	// Persistent Godot output arrays for zero-copy return to GDScript
	static constexpr int kFlowKinds = 6;
	GdFloat32Array mm_near_buf[kFlowKinds];
	GdFloat32Array mm_far_buf[kFlowKinds];
	GdFloat32Array mm_light_buf;
	GdFloat32Array gd_px, gd_py, gd_pz, gd_fx, gd_fz, gd_s, gd_spd;
	GdByteArray gd_is_loop;
	GdInt32Array gd_near_indices, gd_wrapped_indices, gd_step_counts;

	// ---- Ambient Traffic state ----
	struct AmbLut {
		TurnVec<float> px, py, pz, rx, rz;
		int max_i = 0;
	};
	TurnVec<AmbLut> amb_luts;
	struct AmbKindGroup {
		int count = 0;
		TurnVec<int> lut_idx;
		TurnVec<float> length, s, spd, lane_u, y_u, phase, bob_u, rand_a;
		GdFloat32Array buf;
	};
	static constexpr int kAmbMaxKinds = 12;
	int amb_kind_n = 0;
	AmbKindGroup amb_groups[kAmbMaxKinds];
	GdInt32Array gd_amb_counts;

	// Scratch buffers for culling
	GdByteArray gd_cull_out;

	TurnNative() {
		turn_fill_arr(obs_head, -1);
		turn_fill_arr(hash_head, -1);
	}

	// ------------------------------------------------------------------
	// Obstacle check
	// ------------------------------------------------------------------
	bool is_pose_clear_of_obstacles(float px, float py, float pz,
			float rxx, float rxz, float rzx, float rzz,
			float hx, float hz, float hy, float margin_xz = 1.2f) const {
		float ex = fabsf(rxx) * hx + fabsf(rzx) * hz;
		float ez = fabsf(rxz) * hx + fabsf(rzz) * hz;
		if (fabsf(px) < 62.0f + ex && pz - ez < 1990.0f && py > 0.0f && (py - hy) < 76.0f) {
			return false;
		}
		if (obs_boxes.empty()) return true;
		int gx0 = static_cast<int>(floorf((px - ex - margin_xz) / kObsCellM));
		int gx1 = static_cast<int>(floorf((px + ex + margin_xz) / kObsCellM));
		int gz0 = static_cast<int>(floorf((pz - ez - margin_xz) / kObsCellM));
		int gz1 = static_cast<int>(floorf((pz + ez + margin_xz) / kObsCellM));
		for (int gz = gz0; gz <= gz1; ++gz) {
			for (int gx = gx0; gx <= gx1; ++gx) {
				int h = (((gx + 2048) * 73856093) ^ ((gz + 2048) * 19349663)) & kObsHashMask;
				for (int e = obs_head[h]; e != -1; e = obs_entries[e].next) {
					if (obs_entries[e].gx != gx || obs_entries[e].gz != gz) continue;
					const ObsBox &b = obs_boxes[obs_entries[e].oi];
					if (py <= b.y0 + 0.1f || (py - hy - 0.5f) >= b.y1) continue;
					if (fabsf(px - b.cx) < b.hx + ex + margin_xz && fabsf(pz - b.cz) < b.hz + ez + margin_xz) {
						return false;
					}
				}
			}
		}
		return true;
	}

	inline float curv_at_fast(bool is_loop, float s_m) const {
		if (is_loop) {
			if (l_count < 2) return 0.0f;
			float d = fposmod_c(s_m, l_len);
			int i0 = turn_min(static_cast<int>(d), l_count - 2);
			float t = d - static_cast<float>(i0);
			return l_curv[i0] + (l_curv[i0 + 1] - l_curv[i0]) * t;
		}
		if (f_count < 2) return 0.0f;
		float d2 = clampf_c(s_m, 0.0f, f_len);
		int i2 = turn_min(static_cast<int>(d2), f_count - 2);
		float t2 = d2 - static_cast<float>(i2);
		return f_curv[i2] + (f_curv[i2 + 1] - f_curv[i2]) * t2;
	}

	inline void sample_spline(bool is_loop, float s_m, Vec3f &pt, Vec3f &tan_out, uint8_t &pinch_out, uint8_t &merge_out) const {
		if (is_loop) {
			float d = fposmod_c(s_m, l_len);
			int i0 = turn_min(static_cast<int>(d), l_count - 2);
			float t = d - static_cast<float>(i0);
			const Vec3f &p0 = l_pos[i0], &p1 = l_pos[i0 + 1];
			const Vec3f &t0 = l_tan[i0], &t1 = l_tan[i0 + 1];
			pt = { p0.x + (p1.x - p0.x) * t, p0.y + (p1.y - p0.y) * t, p0.z + (p1.z - p0.z) * t };
			tan_out = { t0.x + (t1.x - t0.x) * t, t0.y + (t1.y - t0.y) * t, t0.z + (t1.z - t0.z) * t };
			pinch_out = l_pinch[turn_min(i0, l_count - 1)];
			merge_out = l_merge[turn_min(i0, l_count - 1)];
		} else {
			float d2 = clampf_c(s_m, 0.0f, f_len);
			int i2 = turn_min(static_cast<int>(d2), f_count - 2);
			float t2 = d2 - static_cast<float>(i2);
			const Vec3f &p0 = f_pos[i2], &p1 = f_pos[i2 + 1];
			const Vec3f &t0 = f_tan[i2], &t1 = f_tan[i2 + 1];
			pt = { p0.x + (p1.x - p0.x) * t2, p0.y + (p1.y - p0.y) * t2, p0.z + (p1.z - p0.z) * t2 };
			tan_out = { t0.x + (t1.x - t0.x) * t2, t0.y + (t1.y - t0.y) * t2, t0.z + (t1.z - t0.z) * t2 };
			pinch_out = f_pinch[turn_min(i2, f_count - 1)];
			merge_out = f_merge[turn_min(i2, f_count - 1)];
		}
	}

	void rebuild_flat_hash(float cell_m) {
		turn_fill_arr(hash_head, -1);
		memset(cell_has_special, 0, sizeof(cell_has_special));
		float inv_c = 1.0f / cell_m;
		for (int i = 0; i < n_cars; ++i) {
			if (car_py[i] < -1e8f) {
				hash_next[i] = -1;
				car_h[i] = 0;
				continue;
			}
			int cx = static_cast<int>(floorf(car_px[i] * inv_c)) + 4096;
			int cz = static_cast<int>(floorf(car_pz[i] * inv_c)) + 4096;
			car_cx[i] = cx;
			car_cz[i] = cz;
			int h = ((cx * 73856093) ^ (cz * 19349663)) & kHashMask;
			car_h[i] = h;
			hash_next[i] = hash_head[h];
			hash_head[h] = i;
			if (car_in_pinch[i] != 0 || car_in_merge[i] != 0 || car_is_dodging[i] != 0) {
				for (int dzs = -1; dzs <= 1; ++dzs) {
					int nczs = cz + dzs;
					for (int dxs = -1; dxs <= 1; ++dxs) {
						cell_has_special[(((cx + dxs) * 73856093) ^ (nczs * 19349663)) & kHashMask] = 1;
					}
				}
			}
		}
		for (int ei = 0; ei < ext_n; ++ei) {
			const float *ed = &ext_data[ei * 13];
			float epx = ed[0], epy = ed[1], epz = ed[2], evy = ed[4];
			if (epy > 105.0f && evy >= -15.0f) continue;
			int ecx = static_cast<int>(floorf(epx * inv_c)) + 4096;
			int ecz = static_cast<int>(floorf(epz * inv_c)) + 4096;
			for (int dz = -2; dz <= 2; ++dz) {
				int ncz = ecz + dz;
				for (int dx = -2; dx <= 2; ++dx) {
					int ncx = ecx + dx;
					int h2 = ((ncx * 73856093) ^ (ncz * 19349663)) & kHashMask;
					cell_has_special[h2] = 1;
					for (int j = hash_head[h2]; j != -1; j = hash_next[j]) {
						if (car_cx[j] == ncx && car_cz[j] == ncz) {
							if (fabsf(car_px[j] - epx) <= 56.0f && fabsf(car_pz[j] - epz) <= 56.0f && fabsf(car_py[j] - epy) <= 32.0f) {
								car_special[j] = 1;
							}
						}
					}
				}
			}
		}
	}

	int collect_flat_nbrs(int car_idx, float px, float pz, float cell_m, int cell_rad, int *nbr_buf) const {
		float inv_c = 1.0f / cell_m;
		int cx = static_cast<int>(floorf(px * inv_c)) + 4096;
		int cz = static_cast<int>(floorf(pz * inv_c)) + 4096;
		int cnt = 0;
		for (int dz = -cell_rad; dz <= cell_rad; ++dz) {
			int ncz = cz + dz;
			for (int dx = -cell_rad; dx <= cell_rad; ++dx) {
				int ncx = cx + dx;
				int h = ((ncx * 73856093) ^ (ncz * 19349663)) & kHashMask;
				for (int j = hash_head[h]; j != -1; j = hash_next[j]) {
					if (j != car_idx && car_cx[j] == ncx && car_cz[j] == ncz) {
						if (cnt < 128) nbr_buf[cnt++] = j;
					}
				}
			}
		}
		return cnt;
	}

	void sort_lane(TurnVec<int> &arr, float span) {
		int n = static_cast<int>(arr.size());
		for (int i = 1; i < n; ++i) {
			int ci = arr[i];
			float pcur = car_dir[ci] > 0.0f ? car_s[ci] : (span - car_s[ci]);
			int j = i - 1;
			while (j >= 0) {
				int cj = arr[j];
				float paj = car_dir[cj] > 0.0f ? car_s[cj] : (span - car_s[cj]);
				if (paj <= pcur) break;
				arr[j + 1] = cj;
				--j;
			}
			arr[j + 1] = ci;
		}
	}

	void step_lane_follow(TurnVec<int> &arr, float span, float dt, bool is_feeder, int lane_i) {
		int n = static_cast<int>(arr.size());
		if (n == 0) return;
		if (n >= 2) sort_lane(arr, span);
		bool is_loop = !is_feeder;
		const TurnVec<float> &curv_arr = is_loop ? l_curv : f_curv;
		const TurnVec<float> &min_c_arr = is_loop ? l_min_c70 : f_min_c70;
		const TurnVec<float> &max_c_arr = is_loop ? l_max_c70 : f_max_c70;
		float p_len = is_loop ? l_len : f_len;
		int p_max_i = (is_loop ? l_count : f_count) - 2;
		bool has_tbl = p_max_i >= 0;

		float fsc[128], fmsc[128];
		for (int i = 0; i < n; ++i) {
			int cid = arr[i];
			float ld = car_lat[cid] * car_dir[cid];
			if (has_tbl) {
				float s_v = car_s[cid];
				float d = is_loop ? fposmod_c(s_v, p_len) : clampf_c(s_v, 0.0f, p_len);
				int i0 = turn_min(static_cast<int>(d), p_max_i);
				fsc[i] = clampf_c(1.0f + ld * curv_arr[i0], 0.25f, 1.55f);
				float mc = ld >= 0.0f ? min_c_arr[i0] : max_c_arr[i0];
				fmsc[i] = clampf_c(1.0f + ld * mc, 0.25f, 1.55f);
			} else {
				fsc[i] = 1.0f;
				fmsc[i] = 1.0f;
			}
		}

		int loop_merge_ids[64], loop_merge_n = 0;
		int feeder_merge_ids[64], feeder_merge_n = 0;
		if (is_feeder && lane_i < static_cast<int>(loop_lanes.size())) {
			if (span - car_s[arr[n - 1]] < 220.0f) {
				const auto &l_arr = loop_lanes[lane_i];
				for (int lcid : l_arr) {
					float ds0 = fposmod_c(car_s[lcid] - loop_handoff_s + l_len * 0.5f, l_len) - l_len * 0.5f;
					if (ds0 >= 0.0f && ds0 < 140.0f && loop_merge_n < 64) {
						loop_merge_ids[loop_merge_n++] = lcid;
					}
				}
			}
		} else if (!is_feeder && lane_i < static_cast<int>(feeder_lanes.size())) {
			const auto &f_arr = feeder_lanes[lane_i];
			for (int fcid : f_arr) {
				if (f_len - car_s[fcid] < 180.0f && feeder_merge_n < 64) {
					feeder_merge_ids[feeder_merge_n++] = fcid;
				}
			}
		}

		float dt_sep = 34.0f * turn_max(dt, 0.0001f);
		constexpr float kHeadClr = kCarPlayerHeadroomM + 0.35f;
		for (int i = 0; i < n; ++i) {
			int cid = arr[i];
			float scale_here = fsc[i];
			float min_scale = fmsc[i];
			float des_spd = car_des_spd[cid];
			float cur_spd = car_spd[cid];
			float target_world = des_spd;
			float car_half_l = car_hz[cid];
			bool has_ahead = n >= 2 && (!is_feeder || i < n - 1);
			int acid = -1;
			float ds = 0.0f, a_scale = 1.0f;
			bool vert_clear = false;
			uint8_t is_close = 0;
			if (has_ahead) {
				int ni = (i + 1) % n;
				acid = arr[ni];
				ds = car_s[acid] - car_s[cid];
				if (ds <= 0.0f) ds += span;
				a_scale = fsc[ni];
				float eff_scale = turn_min(min_scale, turn_min(a_scale, fmsc[ni]));
				float world_gap = ds * eff_scale - (car_half_l + car_hz[acid]);
				if (world_gap < 10.0f) is_close = 1;
				if (car_is_dodging[cid] != 0 || car_is_dodging[acid] != 0) {
					float y_a = car_py[cid], y_b = car_py[acid];
					vert_clear = (y_a - car_hy[cid] - kHeadClr >= y_b) || (y_b - car_hy[acid] - kHeadClr >= y_a);
				}
				if (!vert_clear && world_gap < 16.0f) {
					float ahead_world = car_spd[acid] * a_scale;
					if (world_gap < kMinGapM) {
						target_world = turn_min(target_world, turn_max(2.0f, ahead_world - (kMinGapM - world_gap) * 3.8f));
					} else {
						target_world = turn_min(target_world, ahead_world + turn_max(0.0f, (world_gap - kMinGapM) * 1.4f));
					}
				}
			}
			car_close_ahead[cid] = is_close;
			if (is_feeder) {
				if (loop_merge_n > 0) {
					float rem = span - car_s[cid];
					if (rem < 220.0f) {
						for (int li2 = 0; li2 < loop_merge_n; ++li2) {
							int lcid = loop_merge_ids[li2];
							float ls = car_s[lcid];
							float ds_off = fposmod_c(ls - loop_handoff_s + l_len * 0.5f, l_len) - l_len * 0.5f;
							float m_gap = (rem + ds_off) * min_scale - (car_half_l + car_hz[lcid]);
							if (m_gap < 20.0f) {
								float lc_spd = car_spd[lcid] * clampf_c(1.0f + car_lat[lcid] * curv_at_fast(true, ls) * car_dir[lcid], 0.25f, 1.55f);
								if (m_gap < kMinGapM + 1.0f) {
									target_world = turn_min(target_world, turn_max(2.0f, lc_spd - (kMinGapM + 1.0f - m_gap) * 3.5f));
								} else {
									target_world = turn_min(target_world, lc_spd + turn_max(0.0f, (m_gap - (kMinGapM + 1.0f)) * 1.4f));
								}
							}
						}
					}
				}
			} else if (feeder_merge_n > 0) {
				float rem_l = fposmod_c(loop_handoff_s - car_s[cid], l_len);
				if (rem_l < 180.0f) {
					for (int fi2 = 0; fi2 < feeder_merge_n; ++fi2) {
						int fcid = feeder_merge_ids[fi2];
						float rem_f = f_len - car_s[fcid];
						float sep2 = rem_l - rem_f;
						float req2 = car_half_l + car_hz[fcid] + kMinGapM + 2.0f;
						if (sep2 > 0.0f && sep2 < req2 + 12.0f) {
							float fc_spd = car_spd[fcid] * clampf_c(1.0f + car_lat[fcid] * curv_at_fast(false, car_s[fcid]) * car_dir[fcid], 0.25f, 1.55f);
							if (sep2 < req2) {
								target_world = turn_min(target_world, turn_max(2.0f, fc_spd - (req2 - sep2) * 2.4f));
							} else {
								target_world = turn_min(target_world, fc_spd + (sep2 - req2) * 1.2f);
							}
						}
					}
				}
			}
			float target_s = turn_min(target_world / turn_max(scale_here, 0.55f), des_spd * 1.08f);
			float rate = target_s < cur_spd ? 22.0f : 14.0f;
			float next_spd = move_toward_c(cur_spd, target_s, rate * dt);
			if (has_ahead && !vert_clear) {
				float edge_s = ds * turn_min(scale_here, a_scale) - (car_half_l + car_hz[acid]);
				if (edge_s < 2.4f) {
					float tspd_s = turn_max(1.0f, car_spd[acid] * (edge_s < 0.8f ? 0.68f : 0.86f));
					next_spd = move_toward_c(next_spd, tspd_s, dt_sep);
				}
			}
			car_spd[cid] = next_spd;
		}
	}

	void ensure_fut_pose(int j) {
		if (fut_stamp[j] == step_tick) return;
		fut_stamp[j] = step_tick;
		bool b_is_loop = car_is_loop[j] != 0;
		bool b_dodging = car_is_dodging[j] != 0;
		float b_s0 = car_s[j], b_dir = car_dir[j], b_spd = car_spd[j];
		float b_lat0 = car_lat[j] + car_lane_off[j];
		float b_y0 = car_yoff[j];
		float b_dlat0 = b_dodging ? car_dlat[j] : 0.0f;
		float b_dy0 = b_dodging ? car_dy[j] : 0.0f;
		float b_dlat_t = b_dodging ? car_dlat_t[j] : 0.0f;
		float b_dy_t = b_dodging ? car_dy_t[j] : 0.0f;
		bool b_ret = b_dodging && (car_dhold[j] <= 0.0f);
		int base = j * 3;
		const float times[3] = { kFutT0, kFutT1, kFutT2 };
		for (int k = 0; k < 3; ++k) {
			float t_off = times[k];
			float sb = b_s0 + b_dir * b_spd * t_off;
			bool pb_loop = b_is_loop;
			if (!b_is_loop) {
				if (sb >= f_len) {
					pb_loop = true;
					sb = fposmod_c(loop_handoff_s + (sb - f_len), l_len);
				} else {
					sb = clampf_c(sb, 0.0f, f_len);
				}
			} else {
				sb = fposmod_c(sb, l_len);
			}
			Vec3f pt_b, tb;
			uint8_t dummy_p, dummy_m;
			sample_spline(pb_loop, sb, pt_b, tb, dummy_p, dummy_m);
			float rxb_x = -tb.z, rxb_z = tb.x;
			float rxb_l2 = rxb_x * rxb_x + rxb_z * rxb_z;
			float bzx, bzz;
			if (rxb_l2 < 1e-6f) {
				rxb_x = 1.0f; rxb_z = 0.0f; bzx = b_dir; bzz = 0.0f;
			} else {
				float inv = 1.0f / sqrtf(rxb_l2);
				rxb_x *= inv; rxb_z *= inv;
				bzx = rxb_z * b_dir; bzz = -rxb_x * b_dir;
			}
			float d_lat_b = b_dodging ? (b_ret ? move_toward_c(b_dlat0, 0.0f, 4.0f * t_off) : move_toward_c(b_dlat0, b_dlat_t, 5.2f * t_off)) : 0.0f;
			float d_y_b = b_dodging ? (b_ret ? move_toward_c(b_dy0, 0.0f, 4.0f * t_off) : move_toward_c(b_dy0, b_dy_t, 8.6f * t_off)) : 0.0f;
			float b_lat = b_lat0 + d_lat_b;
			int idx = base + k;
			fut_px[idx] = pt_b.x + rxb_x * b_lat;
			fut_py[idx] = pt_b.y + b_y0 + d_y_b;
			fut_pz[idx] = pt_b.z + rxb_z * b_lat;
			fut_rxx[idx] = -bzz;
			fut_rxz[idx] = bzx;
			fut_rzx[idx] = bzx;
			fut_rzz[idx] = bzz;
		}
	}

	bool is_dodge_trajectory_clear(int ai, float dlat, float dy, const int *buf, int nbr_cnt,
			const float *t_samples, int nt, float margin_xz, float margin_y, bool is_return, bool use_fut_cache) {
		float hax = car_hx[ai], haz = car_hz[ai], hay = car_hy[ai];
		bool a_is_loop = car_is_loop[ai] != 0;
		float a_s0 = car_s[ai], a_dir = car_dir[ai], a_spd = car_spd[ai];
		float a_lat_0 = car_lat[ai] + car_lane_off[ai];
		float a_y_0 = car_yoff[ai];
		float a_cur_dlat = car_dlat[ai], a_cur_dy = car_dy[ai];
		bool a_plain = (fabsf(dlat) < 0.04f && fabsf(a_cur_dlat) < 0.04f && fabsf(dy) < 0.04f && fabsf(a_cur_dy) < 0.04f);
		int a_lane = car_lane[ai];
		float lat_rate = is_return ? 4.0f : 5.2f;
		float y_rate = is_return ? 4.0f : 8.6f;

		float pa_x[8], pa_y[8], pa_z[8], pa_rxx[8], pa_rxz[8], pa_rzx[8], pa_rzz[8];
		uint8_t pa_pinch[8];

		if (use_fut_cache && a_plain && nt <= 4) {
			ensure_fut_pose(ai);
			pa_x[0] = car_px[ai]; pa_y[0] = car_py[ai]; pa_z[0] = car_pz[ai];
			pa_rxx[0] = car_rxx[ai]; pa_rxz[0] = car_rxz[ai]; pa_rzx[0] = car_rzx[ai]; pa_rzz[0] = car_rzz[ai];
			pa_pinch[0] = car_in_pinch[ai];
			int afb = ai * 3;
			for (int ti = 1; ti < nt; ++ti) {
				int afk = afb + (ti - 1);
				pa_x[ti] = fut_px[afk]; pa_y[ti] = fut_py[afk]; pa_z[ti] = fut_pz[afk];
				pa_rxx[ti] = fut_rxx[afk]; pa_rxz[ti] = fut_rxz[afk]; pa_rzx[ti] = fut_rzx[afk]; pa_rzz[ti] = fut_rzz[afk];
				pa_pinch[ti] = car_in_pinch[ai];
			}
		} else {
			for (int ti = 0; ti < nt; ++ti) {
				float t_off = t_samples[ti];
				if (t_off <= 0.0001f && a_plain) {
					pa_x[ti] = car_px[ai]; pa_y[ti] = car_py[ai]; pa_z[ti] = car_pz[ai];
					pa_rxx[ti] = car_rxx[ai]; pa_rxz[ti] = car_rxz[ai]; pa_rzx[ti] = car_rzx[ai]; pa_rzz[ti] = car_rzz[ai];
					pa_pinch[ti] = car_in_pinch[ai];
					continue;
				}
				float sa = a_s0 + a_dir * a_spd * t_off;
				bool pa_loop = a_is_loop;
				if (!a_is_loop) {
					if (sa >= f_len) {
						pa_loop = true;
						sa = fposmod_c(loop_handoff_s + (sa - f_len), l_len);
					} else {
						sa = clampf_c(sa, 0.0f, f_len);
					}
				} else {
					sa = fposmod_c(sa, l_len);
				}
				Vec3f pt_a, ta;
				uint8_t p_bits, m_bits;
				sample_spline(pa_loop, sa, pt_a, ta, p_bits, m_bits);
				pa_pinch[ti] = p_bits != 0 ? 1 : 0;
				float rxa_x = -ta.z, rxa_z = ta.x;
				float rxa_l2 = rxa_x * rxa_x + rxa_z * rxa_z;
				float rza_x, rza_z;
				if (rxa_l2 < 1e-6f) {
					rxa_x = 1.0f; rxa_z = 0.0f; rza_x = a_dir; rza_z = 0.0f;
				} else {
					float inv = 1.0f / sqrtf(rxa_l2);
					rxa_x *= inv; rxa_z *= inv;
					rza_x = rxa_z * a_dir; rza_z = -rxa_x * a_dir;
				}
				float ramp_lat = move_toward_c(a_cur_dlat, dlat, lat_rate * t_off);
				float ramp_y = move_toward_c(a_cur_dy, dy, y_rate * t_off);
				float a_lat_t = a_lat_0 + ramp_lat;
				float pax = pt_a.x + rxa_x * a_lat_t;
				float pay = pt_a.y + a_y_0 + ramp_y;
				float paz = pt_a.z + rxa_z * a_lat_t;
				float axx = -rza_z, axz = rza_x;
				if (!a_plain && !is_pose_clear_of_obstacles(pax, pay, paz, axx, axz, rza_x, rza_z, hax, haz, hay, 1.2f)) {
					return false;
				}
				pa_x[ti] = pax; pa_y[ti] = pay; pa_z[ti] = paz;
				pa_rxx[ti] = axx; pa_rxz[ti] = axz; pa_rzx[ti] = rza_x; pa_rzz[ti] = rza_z;
			}
		}

		uint8_t a_loop_b = a_is_loop ? 1 : 0;
		float t_max = nt > 0 ? t_samples[nt - 1] : 0.0f;
		float pa_x0 = pa_x[0], pa_y0 = pa_y[0], pa_z0 = pa_z[0];
		float pa_fx0 = pa_rzx[0], pa_fz0 = pa_rzz[0];
		float a_y_lo = turn_min(pa_y0, pa_y[nt - 1]);
		float a_y_hi = turn_max(pa_y0, pa_y[nt - 1]);
		float a_rad = car_rad[ai];

		for (int ni = 0; ni < nbr_cnt; ++ni) {
			int j = buf[ni];
			uint8_t b_loop_b = car_is_loop[j];
			bool b_is_loop = b_loop_b != 0;
			bool b_dodging = car_is_dodging[j] != 0;
			bool b_diff_lane = (b_loop_b == a_loop_b && car_lane[j] != a_lane);
			if (a_plain && b_diff_lane && !b_dodging && car_in_pinch[j] == 0 && pa_pinch[0] == 0 && pa_pinch[nt - 1] == 0) continue;

			float rx0 = car_px[j] - pa_x0;
			float rz0 = car_pz[j] - pa_z0;
			float r_sum = a_rad + car_rad[j] + margin_xz;
			float r_sum2 = r_sum * r_sum;
			bool same_dir = (pa_fx0 * car_rzx[j] + pa_fz0 * car_rzz[j]) > 0.5f;
			float max_reach = same_dir ? (r_sum + 12.0f * t_max) : (r_sum + 72.0f * t_max);
			if (fabsf(rx0) > max_reach || fabsf(rz0) > max_reach) continue;
			if (!b_dodging) {
				float by0 = car_py[j];
				if ((a_y_lo - hay - margin_y - 2.0f >= by0) || (by0 - car_hy[j] - margin_y - 2.0f >= a_y_hi)) continue;
			}
			float hbx = car_hx[j], hbz = car_hz[j], hby = car_hy[j];
			ensure_fut_pose(j);
			int fbase = j * 3;
			for (int ti = 0; ti < nt; ++ti) {
				float pax = pa_x[ti], pay = pa_y[ti], paz = pa_z[ti];
				float pbx, pby, pbz, bxx, bxz, bzx, bzz;
				if (ti == 0) {
					pbx = car_px[j]; pbz = car_pz[j];
					float dxt = pax - pbx, dzt = paz - pbz;
					if (dxt * dxt + dzt * dzt >= r_sum2) continue;
					pby = car_py[j];
					if ((pay - hay - margin_y >= pby) || (pby - hby - margin_y >= pay)) continue;
					bxx = car_rxx[j]; bxz = car_rxz[j]; bzx = car_rzx[j]; bzz = car_rzz[j];
				} else if (ti <= 3) {
					if (a_plain && b_diff_lane && !b_dodging && pa_pinch[ti] == 0 && car_in_pinch[j] == 0) continue;
					int fk = fbase + (ti - 1);
					pbx = fut_px[fk]; pbz = fut_pz[fk];
					float dxt = pax - pbx, dzt = paz - pbz;
					if (dxt * dxt + dzt * dzt >= r_sum2) continue;
					pby = fut_py[fk];
					if ((pay - hay - margin_y >= pby) || (pby - hby - margin_y >= pay)) continue;
					bxx = fut_rxx[fk]; bxz = fut_rxz[fk]; bzx = fut_rzx[fk]; bzz = fut_rzz[fk];
				} else {
					if (a_plain && b_diff_lane && !b_dodging && pa_pinch[ti] == 0 && car_in_pinch[j] == 0) continue;
					float t_off = t_samples[ti];
					float sb = car_s[j] + car_dir[j] * car_spd[j] * t_off;
					bool pb_loop = b_is_loop;
					if (!b_is_loop) {
						if (sb >= f_len) {
							pb_loop = true;
							sb = fposmod_c(loop_handoff_s + (sb - f_len), l_len);
						} else {
							sb = clampf_c(sb, 0.0f, f_len);
						}
					} else {
						sb = fposmod_c(sb, l_len);
					}
					Vec3f pt_b, tb;
					uint8_t dp, dm;
					sample_spline(pb_loop, sb, pt_b, tb, dp, dm);
					float rxb_x = -tb.z, rxb_z = tb.x;
					float rxb_l2 = rxb_x * rxb_x + rxb_z * rxb_z;
					if (rxb_l2 < 1e-6f) {
						rxb_x = 1.0f; rxb_z = 0.0f; bzx = car_dir[j]; bzz = 0.0f;
					} else {
						float inv = 1.0f / sqrtf(rxb_l2);
						rxb_x *= inv; rxb_z *= inv;
						bzx = rxb_z * car_dir[j]; bzz = -rxb_x * car_dir[j];
					}
					bool b_ret = b_dodging && (car_dhold[j] <= 0.0f);
					float d_lat_b = b_dodging ? (b_ret ? move_toward_c(car_dlat[j], 0.0f, 4.0f * t_off) : move_toward_c(car_dlat[j], car_dlat_t[j], 5.2f * t_off)) : 0.0f;
					float d_y_b = b_dodging ? (b_ret ? move_toward_c(car_dy[j], 0.0f, 4.0f * t_off) : move_toward_c(car_dy[j], car_dy_t[j], 8.6f * t_off)) : 0.0f;
					float b_lat = car_lat[j] + car_lane_off[j] + d_lat_b;
					pbx = pt_b.x + rxb_x * b_lat;
					pby = pt_b.y + car_yoff[j] + d_y_b;
					pbz = pt_b.z + rxb_z * b_lat;
					if (fabsf(pax - pbx) > 26.0f || fabsf(paz - pbz) > 26.0f) continue;
					if ((pay - hay - margin_y >= pby) || (pby - hby - margin_y >= pay)) continue;
					bxx = -bzz; bxz = bzx;
				}
				if (obb_overlaps_xz(pax, paz, pa_rxx[ti], pa_rxz[ti], pa_rzx[ti], pa_rzz[ti], hax, haz,
						pbx, pbz, bxx, bxz, bzx, bzz, hbx, hbz, margin_xz)) {
					return false;
				}
			}
		}

		for (int ei = 0; ei < ext_n; ++ei) {
			const float *ed = &ext_data[ei * 13];
			float epx0 = ed[0], epy0 = ed[1], epz0 = ed[2];
			float evx = ed[3], evy = ed[4], evz = ed[5];
			if (epy0 > 105.0f && evy >= -15.0f) continue;
			if (fabsf(pa_x0 - epx0) > 65.0f || fabsf(pa_z0 - epz0) > 65.0f || fabsf(pa_y0 - epy0) > 36.0f) continue;
			float erxx = ed[6], erxz = ed[7], erzx = ed[8], erzz = ed[9];
			float ehx = ed[10], ehz = ed[11], ehy = ed[12];
			for (int ti = 0; ti < nt; ++ti) {
				float t_off = t_samples[ti];
				float epx = epx0 + evx * t_off;
				float epy = epy0 + evy * t_off;
				float epz = epz0 + evz * t_off;
				float pax = pa_x[ti], paz = pa_z[ti];
				if (fabsf(pax - epx) > 26.0f || fabsf(paz - epz) > 26.0f) continue;
				float pay = pa_y[ti];
				if ((pay - hay - margin_y >= epy) || (epy - ehy - margin_y >= pay)) continue;
				if (obb_overlaps_xz(pax, paz, pa_rxx[ti], pa_rxz[ti], pa_rzx[ti], pa_rzz[ti], hax, haz,
						epx, epz, erxx, erxz, erzx, erzz, ehx, ehz, margin_xz)) {
					return false;
				}
			}
		}
		return true;
	}

	Vec2f pick_clear_dodge_cand(int ai, const int *buf, int nbr_cnt, const float *t_samples, int nt, float margin_xz, float margin_y) {
		float a_base_lat = car_lat[ai];
		for (const Vec2f &cand : kDodgeCands) {
			if (fabsf(a_base_lat + cand.x) > 24.0f) continue;
			if (is_dodge_trajectory_clear(ai, cand.x, cand.y, buf, nbr_cnt, t_samples, nt, margin_xz, margin_y, false, false)) {
				return cand;
			}
		}
		return { 1e10f, 1e10f };
	}

	void step_local_avoidance(int pcar_idx) {
		rebuild_flat_hash(32.0f);
		static constexpr float kCheckTimes[4] = { 0.0f, kFutT0, kFutT1, kFutT2 };
		static constexpr float kReturnVertTimes[6] = { 0.0f, kFutT0, kFutT1, kFutT2, 2.50f, 3.20f };
		constexpr float kPlanMarginY = kCarPlayerHeadroomM + 0.5f;
		constexpr float kCandMarginY = kCarPlayerHeadroomM + 0.35f;
		float l_len_half = l_len * 0.5f;

		int nbr_buf[128], yield_buf[128];
		for (int i = 0; i < n_cars; ++i) {
			if (car_py[i] < -1e8f || i == pcar_idx) continue;
			if (car_special[i] == 0 && cell_has_special[car_h[i]] == 0) continue;
			int cx = car_cx[i], cz = car_cz[i];
			bool a_dodging = car_is_dodging[i] != 0;
			uint8_t a_pbits = car_in_pinch[i];
			bool a_curve_pinch = (a_pbits & 1) != 0;
			bool a_opp_pinch = (a_pbits & 2) != 0;
			bool a_merge = car_in_merge[i] != 0;
			uint8_t a_loop = car_is_loop[i];
			int a_lane = car_lane[i];
			float a_px = car_px[i], a_py = car_py[i], a_pz = car_pz[i];
			float a_fx = car_rzx[i], a_fz = car_rzz[i];

			bool wide_scan = a_merge || a_opp_pinch;
			int scan_rad = wide_scan ? 2 : 1;
			float scan_max_d = wide_scan ? 64.0f : 34.0f;
			int nbr_cnt = 0, yield_cnt = 0;
			for (int dz = -scan_rad; dz <= scan_rad; ++dz) {
				int ncz = cz + dz;
				for (int dx = -scan_rad; dx <= scan_rad; ++dx) {
					int ncx = cx + dx;
					int h = ((ncx * 73856093) ^ (ncz * 19349663)) & kHashMask;
					for (int j = hash_head[h]; j != -1; j = hash_next[j]) {
						if (j != i && car_cx[j] == ncx && car_cz[j] == ncz) {
							float ddx = car_px[j] - a_px;
							float ddz = car_pz[j] - a_pz;
							bool in_near = fabsf(ddx) <= 34.0f && fabsf(ddz) <= 34.0f;
							if (in_near || (wide_scan && fabsf(ddx) <= scan_max_d && fabsf(ddz) <= scan_max_d && (car_is_loop[j] != a_loop || (a_fx * car_rzx[j] + a_fz * car_rzz[j]) < 0.3f))) {
								if (nbr_cnt < 128) nbr_buf[nbr_cnt++] = j;
								bool b_dodging = car_is_dodging[j] != 0;
								bool skip_threat = false;
								if (!a_dodging && !b_dodging && car_is_loop[j] == a_loop) {
									if (car_lane[j] != a_lane) {
										if (!a_curve_pinch && (car_in_pinch[j] & 1) == 0) {
											if ((!a_opp_pinch && (car_in_pinch[j] & 2) == 0) || (a_fx * car_rzx[j] + a_fz * car_rzz[j] > 0.7f)) {
												skip_threat = true;
											}
										}
									} else if (!a_curve_pinch && (car_in_pinch[j] & 1) == 0 && (ddx * ddx + ddz * ddz) > 625.0f) {
										skip_threat = true;
									}
								}
								if (!skip_threat) {
									bool holds_prio = false;
									if (j == pcar_idx) {
										holds_prio = false;
									} else {
										uint8_t b_loop = car_is_loop[j];
										if (a_loop != b_loop) {
											holds_prio = (a_loop > b_loop);
										} else if (car_lane[j] == a_lane) {
											float ds_p = car_s[j] - car_s[i];
											if (a_loop != 0) ds_p = fposmod_c(ds_p + l_len_half, l_len) - l_len_half;
											holds_prio = fabsf(ds_p) > 0.5f ? (ds_p < 0.0f) : (i < j);
										} else {
											holds_prio = a_lane < car_lane[j];
										}
									}
									if (!holds_prio && yield_cnt < 128) {
										yield_buf[yield_cnt++] = j;
									}
								}
							}
						}
					}
				}
			}
			bool has_ext_near = false;
			for (int ei = 0; ei < ext_n; ++ei) {
				const float *ed = &ext_data[ei * 13];
				if (fabsf(ed[0] - a_px) <= 52.0f && fabsf(ed[2] - a_pz) <= 52.0f && fabsf(ed[1] - a_py) <= 32.0f) {
					has_ext_near = true;
					break;
				}
			}
			if (nbr_cnt == 0 && !has_ext_near) continue;
			if (a_dodging) {
				bool has_vert = fabsf(car_dy[i]) > 0.15f || fabsf(car_dy_t[i]) > 0.15f;
				const float *ret_t = has_vert ? kReturnVertTimes : kCheckTimes;
				int ret_nt = has_vert ? 6 : 4;
				if (car_dhold[i] <= 0.12f) {
					if (is_dodge_trajectory_clear(i, 0.0f, 0.0f, nbr_buf, nbr_cnt, ret_t, ret_nt, 1.3f, kPlanMarginY, has_vert, !has_vert)) continue;
				}
				if (fabsf(car_dlat_t[i]) > 0.05f || fabsf(car_dy_t[i]) > 0.05f) {
					if (is_dodge_trajectory_clear(i, car_dlat_t[i], car_dy_t[i], nbr_buf, nbr_cnt, kCheckTimes, 4, 0.9f, kCandMarginY, false, true)) {
						if (car_dhold[i] <= 0.12f) car_dhold[i] = 0.55f;
						continue;
					}
				}
				Vec2f best_c = pick_clear_dodge_cand(i, nbr_buf, nbr_cnt, kCheckTimes, 4, 0.9f, kCandMarginY);
				if (best_c.x < 1e9f) {
					car_dlat_t[i] = best_c.x;
					car_dy_t[i] = best_c.y;
					car_dhold[i] = 0.95f;
					car_dodge_used[i] = 1;
					fut_stamp[i] = -1;
				}
				continue;
			}
			if (yield_cnt == 0 && !has_ext_near) continue;
			if (is_dodge_trajectory_clear(i, 0.0f, 0.0f, yield_buf, yield_cnt, kCheckTimes, 4, 1.5f, kPlanMarginY, false, true)) continue;
			Vec2f best_c2 = pick_clear_dodge_cand(i, nbr_buf, nbr_cnt, kCheckTimes, 4, 0.9f, kCandMarginY);
			if (best_c2.x < 1e9f) {
				car_dlat_t[i] = best_c2.x;
				car_dy_t[i] = best_c2.y;
				car_dhold[i] = 0.95f;
				car_dodge_used[i] = 1;
				car_is_dodging[i] = 1;
				car_special[i] = 1;
				fut_stamp[i] = -1;
			}
		}
	}

	bool is_current_pose_clear_flat(int car_idx, float px, float py, float pz,
			float rxx, float rxz, float rzx, float rzz, float hax, float haz, float hay,
			const int *nbr_buf, int nbr_cnt, float margin_xz, float extra_y) const {
		if (!is_pose_clear_of_obstacles(px, py, pz, rxx, rxz, rzx, rzz, hax, haz, hay, 1.2f)) return false;
		float clear_y = kCarPlayerHeadroomM + extra_y;
		for (int ni = 0; ni < nbr_cnt; ++ni) {
			int j = nbr_buf[ni];
			if (j == car_idx || car_py[j] < -1e8f) continue;
			if (fabsf(car_px[j] - px) > 26.0f || fabsf(car_pz[j] - pz) > 26.0f) continue;
			if ((py - hay - clear_y >= car_py[j]) || (car_py[j] - car_hy[j] - clear_y >= py)) continue;
			if (obb_overlaps_xz(px, pz, rxx, rxz, rzx, rzz, hax, haz,
					car_px[j], car_pz[j], car_rxx[j], car_rxz[j], car_rzx[j], car_rzz[j],
					car_hx[j], car_hz[j], margin_xz)) return false;
		}
		for (int ei = 0; ei < ext_n; ++ei) {
			const float *ed = &ext_data[ei * 13];
			if (fabsf(ed[0] - px) > 26.0f || fabsf(ed[2] - pz) > 26.0f) continue;
			if ((py - hay - clear_y >= ed[1]) || (ed[1] - ed[12] - clear_y >= py)) continue;
			if (obb_overlaps_xz(px, pz, rxx, rxz, rzx, rzz, hax, haz,
					ed[0], ed[2], ed[6], ed[7], ed[8], ed[9], ed[10], ed[11], margin_xz)) return false;
		}
		return true;
	}

	bool car_holds_priority(int a, int b, int pcar_idx) const {
		if (a == pcar_idx) return true;
		if (b == pcar_idx) return false;
		int ra = car_is_loop[a] != 0 ? 0 : 1;
		int rb = car_is_loop[b] != 0 ? 0 : 1;
		if (ra != rb) return ra < rb;
		if (car_lane[a] == car_lane[b]) {
			float span = (ra == 0) ? l_len : f_len;
			float ds = car_s[b] - car_s[a];
			if (ra == 0) ds = fposmod_c(ds + span * 0.5f, span) - span * 0.5f;
			if (fabsf(ds) > 0.5f) return ds < 0.0f;
		}
		if (car_lane[a] != car_lane[b]) return car_lane[a] < car_lane[b];
		return a < b;
	}

	void refresh_one_car_pose(int ci, float time) {
		Vec3f pt2, tan2;
		uint8_t in_p, in_m;
		sample_spline(car_is_loop[ci] != 0, car_s[ci], pt2, tan2, in_p, in_m);
		car_in_pinch[ci] = in_p;
		car_in_merge[ci] = in_m;
		uint8_t is_d = (car_dhold[ci] > 0.0f || fabsf(car_dlat[ci]) > 0.04f || fabsf(car_dy[ci]) > 0.04f ||
						fabsf(car_dlat_t[ci]) > 0.04f || fabsf(car_dy_t[ci]) > 0.04f || car_av_act[ci] != 0) ? 1 : 0;
		car_is_dodging[ci] = is_d;
		car_special[ci] = (in_p != 0 || in_m != 0 || is_d != 0 || car_close_ahead[ci] != 0) ? 1 : 0;

		float bob = sinf(time * 1.35f + car_bob_ph[ci]) * 0.09f;
		float lat_tot = car_lat[ci] + car_lane_off[ci];
		float y_add = car_yoff[ci] + bob;
		if (is_d != 0) {
			lat_tot += car_dlat[ci];
			y_add += car_dy[ci];
			if (car_av_act[ci] != 0 && car_av_dur[ci] > 0.001f) {
				float uu = clampf_c(car_av_t[ci] / car_av_dur[ci], 0.0f, 1.0f);
				float ss = sinf(kPi * uu);
				float bump = ss * ss;
				lat_tot += car_av_lat[ci] * bump;
				y_add += car_av_y[ci] * bump;
			}
		}
		float r_x = -tan2.z, r_z = tan2.x;
		float r_l2 = r_x * r_x + r_z * r_z;
		float fx2, fz2;
		float cdir = car_dir[ci];
		if (r_l2 < 1e-6f) {
			r_x = 1.0f; r_z = 0.0f; fx2 = cdir; fz2 = 0.0f;
		} else {
			if (fabsf(r_l2 - 1.0f) > 0.01f) {
				float inv = 1.0f / sqrtf(r_l2);
				r_x *= inv; r_z *= inv;
			}
			fx2 = r_z * cdir;
			fz2 = -r_x * cdir;
		}
		if (car_vis[ci] == 0) {
			car_py[ci] = -1e9f;
		} else {
			car_px[ci] = pt2.x + r_x * lat_tot;
			car_py[ci] = pt2.y + y_add;
			car_pz[ci] = pt2.z + r_z * lat_tot;
			car_rxx[ci] = -fz2;
			car_rxz[ci] = fx2;
			car_rzx[ci] = fx2;
			car_rzz[ci] = fz2;
		}
	}

	void resolve_residual_overlaps_and_audit(float time, int pcar_idx) {
		rebuild_flat_hash(32.0f);
		bool moved_any = false;
		constexpr float kExtraY = 0.10f;
		constexpr float kCheckY = kCarPlayerHeadroomM + 0.05f;
		int nbr_buf[128];

		for (int i = 0; i < n_cars; ++i) {
			if (car_special[i] == 0 || car_py[i] < -1e8f) continue;
			float pax = car_px[i], pay = car_py[i], paz = car_pz[i];
			float rxx = car_rxx[i], rxz = car_rxz[i], rzx = car_rzx[i], rzz = car_rzz[i];
			float hax = car_hx[i], haz = car_hz[i], hay = car_hy[i];
			bool ca_plain = (car_is_dodging[i] == 0 && car_in_pinch[i] == 0);
			uint8_t ca_loop = car_is_loop[i];
			int ca_lane = car_lane[i];
			int cx = car_cx[i], cz = car_cz[i];

			int conflict = -1;
			for (int dz = -1; dz <= 1 && conflict == -1; ++dz) {
				int ncz = cz + dz;
				for (int dx = -1; dx <= 1 && conflict == -1; ++dx) {
					int ncx = cx + dx;
					int h = ((ncx * 73856093) ^ (ncz * 19349663)) & kHashMask;
					for (int j = hash_head[h]; j != -1; j = hash_next[j]) {
						if (j != i && (j > i || car_special[j] == 0) && car_cx[j] == ncx && car_cz[j] == ncz) {
							float pby = car_py[j];
							if (pby > -1e8f && !((pay - hay - kCheckY >= pby) || (pby - car_hy[j] - kCheckY >= pay))) {
								float pbx = car_px[j], pbz = car_pz[j];
								if (fabsf(pax - pbx) <= 22.0f && fabsf(paz - pbz) <= 22.0f) {
									bool skip_pair = ca_plain && (car_is_loop[j] == ca_loop) && (car_lane[j] != ca_lane) && (car_is_dodging[j] == 0) && (car_in_pinch[j] == 0);
									if (!skip_pair && obb_overlaps_xz(pax, paz, rxx, rxz, rzx, rzz, hax, haz,
											pbx, pbz, car_rxx[j], car_rxz[j], car_rzx[j], car_rzz[j], car_hx[j], car_hz[j], 0.08f)) {
										conflict = j;
										break;
									}
								}
							}
						}
					}
				}
			}
			bool ext_conflict = false;
			if (conflict == -1 && ext_n > 0 && i != pcar_idx) {
				for (int ei = 0; ei < ext_n; ++ei) {
					const float *ed = &ext_data[ei * 13];
					if (fabsf(pax - ed[0]) > 22.0f || fabsf(paz - ed[2]) > 22.0f) continue;
					if ((pay - hay - kCheckY >= ed[1]) || (ed[1] - ed[12] - kCheckY >= pay)) continue;
					if (obb_overlaps_xz(pax, paz, rxx, rxz, rzx, rzz, hax, haz,
							ed[0], ed[2], ed[6], ed[7], ed[8], ed[9], ed[10], ed[11], 0.08f)) {
						ext_conflict = true;
						break;
					}
				}
			}
			if (conflict == -1 && !ext_conflict) continue;

			int m_idx = ext_conflict ? i : (car_holds_priority(i, conflict, pcar_idx) ? conflict : i);
			if (m_idx == pcar_idx && !ext_conflict) {
				m_idx = (conflict == pcar_idx) ? i : conflict;
			}
			if (m_idx == pcar_idx) continue;

			float mp_x = car_px[m_idx], mp_y = car_py[m_idx], mp_z = car_pz[m_idx];
			int m_nbr_cnt = collect_flat_nbrs(m_idx, mp_x, mp_z, 32.0f, 1, nbr_buf);
			float m_rxx = car_rxx[m_idx], m_rxz = car_rxz[m_idx], m_rzx = car_rzx[m_idx], m_rzz = car_rzz[m_idx];
			float m_hx = car_hx[m_idx], m_hz = car_hz[m_idx], m_hy = car_hy[m_idx];
			bool resolved = false;
			for (const Vec2f &cand : kDodgeCands) {
				float dlat = clampf_c(cand.x, -kMaxDodgeLatM, kMaxDodgeLatM);
				float dy = clampf_c(cand.y, kMinDodgeYM, kMaxDodgeYM);
				if (fabsf(car_lat[m_idx] + dlat) > 24.0f) continue;
				float d_lat_delta = dlat - car_dlat[m_idx];
				float cpx_c = mp_x + m_rxx * d_lat_delta;
				float cpy_c = mp_y + (dy - car_dy[m_idx]);
				float cpz_c = mp_z + m_rxz * d_lat_delta;
				if (is_current_pose_clear_flat(m_idx, cpx_c, cpy_c, cpz_c, m_rxx, m_rxz, m_rzx, m_rzz, m_hx, m_hz, m_hy, nbr_buf, m_nbr_cnt, 0.25f, kExtraY)) {
					if (ext_conflict) {
						car_dlat_t[m_idx] = dlat;
						car_dy_t[m_idx] = dy;
						car_dhold[m_idx] = 0.95f;
						car_dodge_used[m_idx] = 1;
						car_is_dodging[m_idx] = 1;
						car_special[m_idx] = 1;
						resolved = true;
						break;
					}
					car_dlat[m_idx] = dlat; car_dy[m_idx] = dy;
					car_dlat_t[m_idx] = dlat; car_dy_t[m_idx] = dy;
					car_dlat_v[m_idx] = 0.0f; car_dy_v[m_idx] = 0.0f;
					car_dhold[m_idx] = 0.85f;
					car_dodge_used[m_idx] = 1;
					refresh_one_car_pose(m_idx, time);
					moved_any = true;
					resolved = true;
					break;
				}
			}
			if (!resolved) {
				static constexpr float kAltYs[9] = { 10.0f, 12.0f, 14.0f, -9.8f, 16.0f, 18.0f, 20.0f, 22.0f, 24.0f };
				static constexpr float kAltLats[3] = { 0.0f, 4.2f, -4.2f };
				for (int yi = 0; yi < 9 && !resolved; ++yi) {
					float ay = kAltYs[yi];
					for (int li = 0; li < 3 && !resolved; ++li) {
						float dlat_a = clampf_c(kAltLats[li], -kMaxDodgeLatM, kMaxDodgeLatM);
						if (fabsf(car_lat[m_idx] + dlat_a) > 24.0f) continue;
						float d_lat_d = dlat_a - car_dlat[m_idx];
						float cpx_a = mp_x + m_rxx * d_lat_d;
						float cpy_a = mp_y + (ay - car_dy[m_idx]);
						float cpz_a = mp_z + m_rxz * d_lat_d;
						if (is_current_pose_clear_flat(m_idx, cpx_a, cpy_a, cpz_a, m_rxx, m_rxz, m_rzx, m_rzz, m_hx, m_hz, m_hy, nbr_buf, m_nbr_cnt, 0.2f, kExtraY)) {
							car_dlat[m_idx] = dlat_a; car_dlat_t[m_idx] = dlat_a; car_dlat_v[m_idx] = 0.0f;
							car_dy[m_idx] = ay; car_dy_t[m_idx] = clampf_c(ay, kMinDodgeYM, kMaxDodgeYM); car_dy_v[m_idx] = 0.0f;
							car_dhold[m_idx] = 0.95f;
							car_dodge_used[m_idx] = 1;
							refresh_one_car_pose(m_idx, time);
							moved_any = true;
							resolved = true;
						}
					}
				}
			}
		}
		if (moved_any) rebuild_flat_hash(32.0f);

		// Audit residual collisions
		for (int i = 0; i < n_cars; ++i) {
			if (car_special[i] == 0 || car_py[i] < -1e8f) continue;
			float pax = car_px[i], pay = car_py[i], paz = car_pz[i];
			bool ca_plain = (car_is_dodging[i] == 0 && car_in_pinch[i] == 0);
			uint8_t ca_loop = car_is_loop[i];
			int ca_lane = car_lane[i];
			int cx = car_cx[i], cz = car_cz[i];
			for (int dz = -1; dz <= 1; ++dz) {
				int ncz = cz + dz;
				for (int dx = -1; dx <= 1; ++dx) {
					int ncx = cx + dx;
					int h = ((ncx * 73856093) ^ (ncz * 19349663)) & kHashMask;
					for (int j = hash_head[h]; j != -1; j = hash_next[j]) {
						if (j != i && (j > i || car_special[j] == 0) && car_cx[j] == ncx && car_cz[j] == ncz) {
							if (!(ca_plain && car_is_loop[j] == ca_loop && car_lane[j] != ca_lane && car_is_dodging[j] == 0 && car_in_pinch[j] == 0)) {
								float pby = car_py[j];
								if (pby > -1e8f && !((pay - car_hy[i] - kCarPlayerHeadroomM >= pby) || (pby - car_hy[j] - kCarPlayerHeadroomM >= pay))) {
									if (fabsf(pax - car_px[j]) <= 22.0f && fabsf(paz - car_pz[j]) <= 22.0f) {
										if (obb_overlaps_xz(pax, paz, car_rxx[i], car_rxz[i], car_rzx[i], car_rzz[i], car_hx[i], car_hz[i],
												car_px[j], car_pz[j], car_rxx[j], car_rxz[j], car_rzx[j], car_rzz[j], car_hx[j], car_hz[j], 0.0f)) {
											collision_count += 1;
										}
									}
								}
							}
						}
					}
				}
			}
		}
	}

	void pack_flow_multimeshes(bool has_cam, Vec3f cam_pos_m, const float *planes, int n_planes, int pcar_idx, int32_t *out_counts) {
		int near_cnt[kFlowKinds] = { 0 };
		int far_cnt[kFlowKinds] = { 0 };
		float *near_p[kFlowKinds] = { nullptr };
		float *far_p[kFlowKinds] = { nullptr };
		for (int k = 0; k < kFlowKinds; ++k) {
			near_p[k] = mm_near_buf[k].write_ptr();
			far_p[k] = mm_far_buf[k].write_ptr();
		}
		float *light_p = mm_light_buf.write_ptr();
		int light_cnt = 0;
		int max_lights = static_cast<int>(mm_light_buf.size() / 16);

		const float kNearD2 = flow_near_d2;
		constexpr float kFarD2 = 1550.0f * 1550.0f;
		const float kLightD2 = flow_light_d2;
		constexpr float kLyFr = -0.34f * kU;
		constexpr float kLySd = -0.44f * kU;

		for (int i = 0; i < n_cars; ++i) {
			float py = car_py[i];
			if (py < -1e8f) continue;
			float ox = car_px[i] * kU;
			float oy = py * kU;
			float oz = car_pz[i] * kU;

			bool use_near = true;
			bool draw_light = (light_p != nullptr);
			if (has_cam) {
				float dx = car_px[i] - cam_pos_m.x;
				float dy = py - cam_pos_m.y;
				float dz = car_pz[i] - cam_pos_m.z;
				float d2 = dx * dx + dy * dy + dz * dz;
				if (d2 > kFarD2) continue;
				// Exact 6-plane world frustum culling (generous +4.5m bounding sphere margin so lights/edges never pop)
				if (n_planes > 0 && i != pcar_idx) {
					float rad_w = (car_rad[i] + 4.5f) * kU;
					if (!sphere_in_frustum(ox, oy - car_hy[i] * 0.5f * kU, oz, rad_w, planes, n_planes)) {
						continue;
					}
				}
				use_near = (d2 < kNearD2) || (i == pcar_idx);
				draw_light = (light_p != nullptr) && (d2 < kLightD2);
			}

			int ki = car_kind_idx[i];
			float rxx = car_rxx[i], rxz = car_rxz[i], rzx = car_rzx[i], rzz = car_rzz[i];
			float rxx_s = rxx * kU, rxz_s = rxz * kU, rzx_s = rzx * kU, rzz_s = rzz * kU;

			if (use_near) {
				float *dst = near_p[ki];
				if (dst) {
					int idx = near_cnt[ki]++;
					float *b = dst + idx * 20;
					b[0] = rxx_s; b[1] = 0.0f; b[2] = -rzx_s; b[3] = ox;
					b[4] = 0.0f;  b[5] = kU;   b[6] = 0.0f;   b[7] = oy;
					b[8] = rxz_s; b[9] = 0.0f; b[10] = -rzz_s; b[11] = oz;
					b[12] = 1.0f; b[13] = 1.0f; b[14] = 1.0f; b[15] = 1.0f;
					b[16] = car_paint_r[i]; b[17] = car_paint_g[i]; b[18] = car_paint_b[i]; b[19] = 1.0f;
				}
			} else {
				float *dst = far_p[ki];
				if (dst) {
					int idx = far_cnt[ki]++;
					float *b = dst + idx * 20;
					b[0] = rxx_s; b[1] = 0.0f; b[2] = -rzx_s; b[3] = ox;
					b[4] = 0.0f;  b[5] = kU;   b[6] = 0.0f;   b[7] = oy;
					b[8] = rxz_s; b[9] = 0.0f; b[10] = -rzz_s; b[11] = oz;
					b[12] = 1.0f; b[13] = 1.0f; b[14] = 1.0f; b[15] = 1.0f;
					b[16] = car_paint_r[i]; b[17] = car_paint_g[i]; b[18] = car_paint_b[i]; b[19] = 1.0f;
				}
			}

			if (draw_light && light_cnt + 4 <= max_lights) {
				float fsx = light_f_sx[i], rsx = light_r_sx[i], ssz = light_s_sz[i];
				float flz = light_f_lz[i], rlz = light_r_lz[i], slx = light_s_lx[i];
				const float *lc = &light_cols[i * 12];

				// Front bar
				float *l0 = light_p + (light_cnt + 0) * 16;
				l0[0] = rxx * fsx; l0[1] = 0.0f; l0[2] = -rzx * 0.32f; l0[3] = ox - rzx * flz;
				l0[4] = 0.0f;      l0[5] = 0.24f; l0[6] = 0.0f;        l0[7] = oy + kLyFr;
				l0[8] = rxz * fsx; l0[9] = 0.0f; l0[10] = -rzz * 0.32f; l0[11] = oz - rzz * flz;
				l0[12] = lc[0]; l0[13] = lc[1]; l0[14] = lc[2]; l0[15] = 1.0f;

				// Rear bar
				float *l1 = light_p + (light_cnt + 1) * 16;
				l1[0] = rxx * rsx; l1[1] = 0.0f; l1[2] = -rzx * 0.28f; l1[3] = ox - rzx * rlz;
				l1[4] = 0.0f;      l1[5] = 0.22f; l1[6] = 0.0f;        l1[7] = oy + kLyFr;
				l1[8] = rxz * rsx; l1[9] = 0.0f; l1[10] = -rzz * 0.28f; l1[11] = oz - rzz * rlz;
				l1[12] = lc[3]; l1[13] = lc[4]; l1[14] = lc[5]; l1[15] = 1.0f;

				// Side bars (-X and +X)
				float sbx = rxx * 0.18f, sbz = rxz * 0.18f;
				float szx = -rzx * ssz, szz = -rzz * ssz;
				float *l2 = light_p + (light_cnt + 2) * 16;
				l2[0] = sbx; l2[1] = 0.0f; l2[2] = szx; l2[3] = ox - rxx * slx;
				l2[4] = 0.0f; l2[5] = 0.20f; l2[6] = 0.0f; l2[7] = oy + kLySd;
				l2[8] = sbz; l2[9] = 0.0f; l2[10] = szz; l2[11] = oz - rxz * slx;
				l2[12] = lc[6]; l2[13] = lc[7]; l2[14] = lc[8]; l2[15] = 1.0f;

				float *l3 = light_p + (light_cnt + 3) * 16;
				l3[0] = sbx; l3[1] = 0.0f; l3[2] = szx; l3[3] = ox + rxx * slx;
				l3[4] = 0.0f; l3[5] = 0.20f; l3[6] = 0.0f; l3[7] = oy + kLySd;
				l3[8] = sbz; l3[9] = 0.0f; l3[10] = szz; l3[11] = oz + rxz * slx;
				l3[12] = lc[6]; l3[13] = lc[7]; l3[14] = lc[8]; l3[15] = 1.0f;

				light_cnt += 4;
			}
		}

		for (int k = 0; k < kFlowKinds; ++k) {
			out_counts[k] = near_cnt[k];
			out_counts[kFlowKinds + k] = far_cnt[k];
		}
		out_counts[12] = light_cnt;
	}
};

// ============================================================================
// Method Dispatchers
// ============================================================================


static inline float sky_h12(float px, float py) {
	float x = px * 0.1031f; x -= floorf(x);
	float y = py * 0.1031f; y -= floorf(y);
	float z = x;
	float dot = x * (y + 33.33f) + y * (z + 33.33f) + z * (x + 33.33f);
	x += dot; y += dot; z += dot;
	float r = (x + y) * z;
	return r - floorf(r);
}

static inline float sky_vnoise(float px, float py) {
	float ix = floorf(px), iy = floorf(py);
	float fx = px - ix, fy = py - iy;
	float ux = fx * fx * (3.0f - 2.0f * fx);
	float uy = fy * fy * (3.0f - 2.0f * fy);
	float a = sky_h12(ix, iy);
	float b = sky_h12(ix + 1.0f, iy);
	float c = sky_h12(ix, iy + 1.0f);
	float d = sky_h12(ix + 1.0f, iy + 1.0f);
	float ab = a + (b - a) * ux;
	float cd = c + (d - c) * ux;
	return ab + (cd - ab) * uy;
}

static inline float sky_fbm(float px, float py, int oct) {
	float s = 0.0f, a = 0.5f;
	for (int i = 0; i < oct; ++i) {
		s += a * sky_vnoise(px, py);
		px = px * 2.03f + 13.7f;
		py = py * 2.03f + 7.3f;
		a *= 0.5f;
	}
	return s;
}

static inline float sky_smoothstep(float e0, float e1, float x) {
	float t = clampf_c((x - e0) / (e1 - e0), 0.0f, 1.0f);
	return t * t * (3.0f - 2.0f * t);
}

static void bake_rooftop_sky_rgb32f(int w, int h, const float *p, int64_t np, float *out_rgb) {
	// p layout (30 floats):
	// 0..2 zenith, 3..5 mid, 6..8 horizon, 9..11 glow_a, 12..14 glow_b,
	// 15..17 cloud_dark, 18..20 cloud_lit, 21 cloud_cover, 22 moon_energy,
	// 23..25 moon_dir, 26 stars, 27 smog, 28 rain_haze, 29 sky_gain
	auto gp = [&](int idx, float def) -> float { return (idx < np) ? p[idx] : def; };
	Vec3f zenith{ gp(0, 0.0055f), gp(1, 0.0095f), gp(2, 0.0290f) };
	Vec3f mid_c{ gp(3, 0.0185f), gp(4, 0.0265f), gp(5, 0.0700f) };
	Vec3f horiz{ gp(6, 0.0680f), gp(7, 0.0740f), gp(8, 0.1620f) };
	Vec3f glow1{ gp(9, 0.520f), gp(10, 0.240f), gp(11, 0.680f) };
	Vec3f glow2{ gp(12, 0.110f), gp(13, 0.440f), gp(14, 0.820f) };
	Vec3f c_dark{ gp(15, 0.0065f), gp(16, 0.0095f), gp(17, 0.0240f) };
	Vec3f c_lit{ gp(18, 0.0420f), gp(19, 0.0480f), gp(20, 0.1050f) };
	float cloud_cover = gp(21, 0.81f);
	float moon_energy = gp(22, 0.58f);
	Vec3f mdir{ gp(23, 0.34f), gp(24, 0.46f), gp(25, -0.82f) };
	float mlen = sqrtf(mdir.x * mdir.x + mdir.y * mdir.y + mdir.z * mdir.z);
	if (mlen > 1e-5f) { mdir.x /= mlen; mdir.y /= mlen; mdir.z /= mlen; }
	float stars = gp(26, 0.10f);
	float smog = gp(27, 0.68f);
	float rain_haze = gp(28, 0.75f);
	float sky_gain = gp(29, 1.0f);

	for (int iy = 0; iy < h; ++iy) {
		float v = (static_cast<float>(iy) + 0.5f) / static_cast<float>(h);
		float lat = (0.5f - v) * kPi;
		float y = sinf(lat);
		float cos_lat = cosf(lat);
		float up = clampf_c(y, 0.0f, 1.0f);
		float sm_mid = sky_smoothstep(-0.02f, 0.34f, y);
		float sm_zen = sky_smoothstep(0.14f, 0.92f, powf(up, 0.62f));
		float band = expf(-turn_max(y, 0.0f) * 26.0f);
		float low_haze = expf(-turn_max(y, 0.0f) * 6.0f);
		float exp9 = expf(-turn_max(y, 0.0f) * 9.0f);
		float under = expf(-turn_max(y, 0.0f) * 7.0f);
		float hz22 = expf(-turn_max(y, 0.0f) * 22.0f);
		float moon_block = 1.0f - 0.55f * (1.0f - sky_smoothstep(0.35f, 0.9f, y));
		float horizon_f = expf(-fabsf(y - 0.015f) * 16.0f);
		float haze_mix = smog * rain_haze * horizon_f * 0.55f;
		Vec3f haze_t{ horiz.x * 0.55f + glow1.x * 0.35f, horiz.y * 0.55f + glow1.y * 0.35f, horiz.z * 0.55f + glow1.z * 0.35f };

		for (int ix = 0; ix < w; ++ix) {
			float u = (static_cast<float>(ix) + 0.5f) / static_cast<float>(w);
			float az = (u - 0.5f) * 2.0f * kPi;
			float dx = cos_lat * cosf(az);
			float dz = cos_lat * sinf(az);

			float lobes = turn_max(0.58f + 0.20f * sinf(az * 2.0f + 1.7f)
				+ 0.12f * sinf(az * 5.0f - 0.6f) + 0.07f * sinf(az * 11.0f + 2.3f), 0.18f);
			float c_az2 = turn_max(cosf(az - 2.35f), 0.0f);
			float cyan_lobe = c_az2 * c_az2 * c_az2;
			cyan_lobe *= cyan_lobe;

			Vec3f col{
				horiz.x + (mid_c.x - horiz.x) * sm_mid,
				horiz.y + (mid_c.y - horiz.y) * sm_mid,
				horiz.z + (mid_c.z - horiz.z) * sm_mid
			};
			col.x += (zenith.x - col.x) * sm_zen;
			col.y += (zenith.y - col.y) * sm_zen;
			col.z += (zenith.z - col.z) * sm_zen;

			float g1_k = band * lobes * 0.55f + low_haze * 0.022f;
			col.x += glow1.x * g1_k + glow2.x * exp9 * cyan_lobe * 0.22f;
			col.y += glow1.y * g1_k + glow2.y * exp9 * cyan_lobe * 0.22f;
			col.z += glow1.z * g1_k + glow2.z * exp9 * cyan_lobe * 0.22f;

			if (y > -0.03f) {
				float py = turn_max(y, 0.012f);
				float inv_py = 1.05f / (py + 0.075f);
				float cx = dx * inv_py, cz = dz * inv_py;
				float warp = sky_fbm(cx * 0.55f, cz * 0.55f, 2);
				float qx = cx * 1.45f + warp * 0.85f;
				float qz = cz * 1.45f + warp * 0.45f;
				float n = sky_fbm(qx, qz, 4);
				float n2 = sky_fbm(cx * 4.1f, cz * 4.1f, 3);
				float shape = n * 0.74f + n2 * 0.26f;
				float lo = 0.55f + (0.30f - 0.55f) * cloud_cover;
				float hi = lo + (0.22f + (0.12f - 0.22f) * cloud_cover);
				float cov = sky_smoothstep(lo, hi, shape) * sky_smoothstep(-0.015f, 0.05f, y) * 0.95f;

				float sh_k = (0.25f + 1.05f * sky_smoothstep(0.28f, 0.78f, shape)) * (0.72f + 0.55f * n2);
				Vec3f lit{
					(c_dark.x + (c_lit.x - c_dark.x) * under) * sh_k + glow1.x * hz22 * lobes * 0.42f + glow2.x * hz22 * cyan_lobe * 0.20f,
					(c_dark.y + (c_lit.y - c_dark.y) * under) * sh_k + glow1.y * hz22 * lobes * 0.42f + glow2.y * hz22 * cyan_lobe * 0.20f,
					(c_dark.z + (c_lit.z - c_dark.z) * under) * sh_k + glow1.z * hz22 * lobes * 0.42f + glow2.z * hz22 * cyan_lobe * 0.20f
				};
				col.x += (lit.x - col.x) * cov;
				col.y += (lit.y - col.y) * cov;
				col.z += (lit.z - col.z) * cov;
			}

			float mdot = clampf_c(dx * mdir.x + y * mdir.y + dz * mdir.z, 0.0f, 1.0f);
			if (mdot > 0.85f) {
				float m70 = powf(mdot, 70.0f) * 0.06f * moon_energy;
				float m2400 = (mdot > 0.992f) ? (powf(mdot, 2400.0f) * 1.6f * moon_energy * moon_block) : 0.0f;
				col.x += 0.72f * m2400 + 0.34f * m70;
				col.y += 0.78f * m2400 + 0.40f * m70;
				col.z += 0.96f * m2400 + 0.62f * m70;
			}

			if (y > 0.04f && stars > 0.001f) {
				float inv_sy = 54.0f / (y + 0.30f);
				float spx = dx * inv_sy, spz = dz * inv_sy;
				float six = floorf(spx), siz = floorf(spz);
				float s = sky_h12(six, siz);
				if (s >= 0.9965f) {
					float fx_s = spx - six - 0.5f, fz_s = spz - siz - 0.5f;
					float sbase = clampf_c(1.0f - sqrtf(fx_s * fx_s + fz_s * fz_s) * 2.0f, 0.0f, 1.0f);
					float s2 = sbase * sbase; s2 *= s2; s2 *= s2;
					float st = s2 * sky_smoothstep(0.04f, 0.4f, y) * stars * (1.0f - cloud_cover * 0.75f) * 2.2f;
					col.x += 0.80f * st;
					col.y += 0.86f * st;
					col.z += 1.00f * st;
				}
			}

			col.x += (haze_t.x - col.x) * haze_mix;
			col.y += (haze_t.y - col.y) * haze_mix;
			col.z += (haze_t.z - col.z) * haze_mix;

			if (y < -0.02f) {
				float b_t = sky_smoothstep(0.0f, 0.45f, -y);
				float b_m = sky_smoothstep(0.0f, 0.22f, -y);
				Vec3f below{
					horiz.x * 0.32f + (0.012f - horiz.x * 0.32f) * b_t,
					horiz.y * 0.32f + (0.014f - horiz.y * 0.32f) * b_t,
					horiz.z * 0.32f + (0.024f - horiz.z * 0.32f) * b_t
				};
				col.x += (below.x - col.x) * b_m;
				col.y += (below.y - col.y) * b_m;
				col.z += (below.z - col.z) * b_m;
			}

			float *dst = out_rgb + (iy * w + ix) * 3;
			dst[0] = turn_max(col.x, 0.0f) * sky_gain;
			dst[1] = turn_max(col.y, 0.0f) * sky_gain;
			dst[2] = turn_max(col.z, 0.0f) * sky_gain;
		}
	}
}

enum MethodId : intptr_t {
	M_CULL_AABBS = 1,
	M_CULL_SPHERES,
	M_FLOW_INIT_PATHS,
	M_FLOW_INIT_OBSTACLES,
	M_FLOW_INIT_CARS,
	M_FLOW_SYNC_STATE,
	M_FLOW_STEP,
	M_FLOW_GET_NEAR_BUF,
	M_FLOW_GET_FAR_BUF,
	M_FLOW_GET_LIGHT_BUF,
	M_FLOW_GET_PX,
	M_FLOW_GET_PY,
	M_FLOW_GET_PZ,
	M_FLOW_GET_FX,
	M_FLOW_GET_FZ,
	M_FLOW_GET_S,
	M_FLOW_GET_SPD,
	M_FLOW_GET_IS_LOOP,
	M_FLOW_GET_NEAR_INDICES,
	M_FLOW_GET_WRAPPED_INDICES,
	M_FLOW_GET_TELEMETRY,
	M_FLOW_RESET_TELEMETRY,
	M_AMBIENT_INIT,
	M_AMBIENT_STEP,
	M_AMBIENT_GET_BUF,
	M_NEAREST_ON_SEG_PARTS,
	M_SELF_SWEEP_HIT,
	M_BLADES_NEAR_SWEPT,
	M_LOS_BLOCKED_2D,
	M_SOLVE_MOVE_AABB,
	M_BAKE_SKY_PANO,
	M_WELD_MESH_INDICES,
	M_FLOW_SET_LOD_DISTS,
};

static inline double arg_float(GDExtensionConstVariantPtr v) {
	GDExtensionVariantType t = g_api.variant_get_type(v);
	if (t == GDEXTENSION_VARIANT_TYPE_FLOAT) {
		return *reinterpret_cast<const double *>(g_api.ptr_float(const_cast<void *>(v)));
	}
	if (t == GDEXTENSION_VARIANT_TYPE_INT) {
		return static_cast<double>(*reinterpret_cast<const int64_t *>(g_api.ptr_int(const_cast<void *>(v))));
	}
	return 0.0;
}

static inline int64_t arg_int(GDExtensionConstVariantPtr v) {
	GDExtensionVariantType t = g_api.variant_get_type(v);
	if (t == GDEXTENSION_VARIANT_TYPE_INT) {
		return *reinterpret_cast<const int64_t *>(g_api.ptr_int(const_cast<void *>(v)));
	}
	if (t == GDEXTENSION_VARIANT_TYPE_FLOAT) {
		return static_cast<int64_t>(*reinterpret_cast<const double *>(g_api.ptr_float(const_cast<void *>(v))));
	}
	return 0;
}

static inline bool arg_bool(GDExtensionConstVariantPtr v) {
	if (g_api.variant_get_type(v) == GDEXTENSION_VARIANT_TYPE_BOOL) {
		return *reinterpret_cast<const GDExtensionBool *>(g_api.ptr_bool(const_cast<void *>(v))) != 0;
	}
	return arg_int(v) != 0;
}

static inline Vec3f arg_v3(GDExtensionConstVariantPtr v) {
	if (g_api.variant_get_type(v) == GDEXTENSION_VARIANT_TYPE_VECTOR3) {
		return *reinterpret_cast<const Vec3f *>(g_api.ptr_v3(const_cast<void *>(v)));
	}
	return { 0.0f, 0.0f, 0.0f };
}

static void dispatch_method(void *method_userdata, GDExtensionClassInstancePtr p_instance,
		const GDExtensionConstVariantPtr *p_args, GDExtensionInt p_arg_count,
		GDExtensionVariantPtr r_return, GDExtensionCallError *r_error) {
	if (r_error) r_error->error = GDEXTENSION_CALL_OK;
	if (r_return) {
		GDExtensionBool default_ok = 1;
		g_api.var_from_bool(r_return, &default_ok);
	}
	auto *self = static_cast<TurnNative *>(p_instance);
	if (!self) return;
	auto mid = static_cast<MethodId>(reinterpret_cast<intptr_t>(method_userdata));

	VarViewScope views;
	switch (mid) {
		case M_CULL_AABBS: {
			if (p_arg_count < 2) return;
			int64_t na = 0, np = 0;
			const float *aabbs = views.f32(p_args[0], na);
			const float *planes = views.f32(p_args[1], np);
			int count = static_cast<int>(na / 6);
			int n_planes = static_cast<int>(np / 4);
			self->gd_cull_out.resize(count);
			uint8_t *out = self->gd_cull_out.write_ptr();
			for (int i = 0; i < count; ++i) {
				const float *b = aabbs + i * 6;
				uint8_t vis = 1;
				for (int p = 0; p < n_planes; ++p) {
					const float *pl = planes + p * 4;
					float px = pl[0] >= 0.0f ? b[0] : b[3];
					float py = pl[1] >= 0.0f ? b[1] : b[4];
					float pz = pl[2] >= 0.0f ? b[2] : b[5];
					if (pl[0] * px + pl[1] * py + pl[2] * pz - pl[3] > 0.0f) {
						vis = 0;
						break;
					}
				}
				out[i] = vis;
			}
			g_api.var_from_u8(r_return, &self->gd_cull_out.raw);
			break;
		}
		case M_CULL_SPHERES: {
			if (p_arg_count < 2) return;
			int64_t ns = 0, np = 0;
			const float *sph = views.f32(p_args[0], ns);
			const float *planes = views.f32(p_args[1], np);
			int count = static_cast<int>(ns / 4);
			int n_planes = static_cast<int>(np / 4);
			self->gd_cull_out.resize(count);
			uint8_t *out = self->gd_cull_out.write_ptr();
			for (int i = 0; i < count; ++i) {
				const float *s = sph + i * 4;
				out[i] = sphere_in_frustum(s[0], s[1], s[2], s[3], planes, n_planes) ? 1 : 0;
			}
			g_api.var_from_u8(r_return, &self->gd_cull_out.raw);
			break;
		}
		case M_FLOW_INIT_PATHS: {
			if (p_arg_count < 17) return;
			int64_t nf = 0;
			const float *fp_f = views.f32(p_args[0], nf);
			int64_t n = nf / 3;
			self->f_count = static_cast<int>(n);
			const Vec3f *fp = reinterpret_cast<const Vec3f *>(fp_f);
			if (fp && n > 0) self->f_pos.assign(fp, fp + n);
			const float *ft_f = views.f32(p_args[1], nf);
			const Vec3f *ft = reinterpret_cast<const Vec3f *>(ft_f);
			if (ft && nf / 3 > 0) self->f_tan.assign(ft, ft + (nf / 3));
			const float *fc = views.f32(p_args[2], n);
			if (fc && n > 0) self->f_curv.assign(fc, fc + n);
			const float *fmn = views.f32(p_args[3], n);
			if (fmn && n > 0) self->f_min_c70.assign(fmn, fmn + n);
			const float *fmx = views.f32(p_args[4], n);
			if (fmx && n > 0) self->f_max_c70.assign(fmx, fmx + n);
			const uint8_t *fpi = views.u8(p_args[5], n);
			if (fpi && n > 0) self->f_pinch.assign(fpi, fpi + n);
			const uint8_t *fme = views.u8(p_args[6], n);
			if (fme && n > 0) self->f_merge.assign(fme, fme + n);
			self->f_len = static_cast<float>(arg_float(p_args[7]));

			const float *lp_f = views.f32(p_args[8], nf);
			n = nf / 3;
			self->l_count = static_cast<int>(n);
			const Vec3f *lp = reinterpret_cast<const Vec3f *>(lp_f);
			if (lp && n > 0) self->l_pos.assign(lp, lp + n);
			const float *lt_f = views.f32(p_args[9], nf);
			const Vec3f *lt = reinterpret_cast<const Vec3f *>(lt_f);
			if (lt && nf / 3 > 0) self->l_tan.assign(lt, lt + (nf / 3));
			const float *lc = views.f32(p_args[10], n);
			if (lc && n > 0) self->l_curv.assign(lc, lc + n);
			const float *lmn = views.f32(p_args[11], n);
			if (lmn && n > 0) self->l_min_c70.assign(lmn, lmn + n);
			const float *lmx = views.f32(p_args[12], n);
			if (lmx && n > 0) self->l_max_c70.assign(lmx, lmx + n);
			const uint8_t *lpi = views.u8(p_args[13], n);
			if (lpi && n > 0) self->l_pinch.assign(lpi, lpi + n);
			const uint8_t *lme = views.u8(p_args[14], n);
			if (lme && n > 0) self->l_merge.assign(lme, lme + n);
			self->l_len = static_cast<float>(arg_float(p_args[15]));
			self->loop_handoff_s = static_cast<float>(arg_float(p_args[16]));
			break;
		}
		case M_FLOW_INIT_OBSTACLES: {
			if (p_arg_count < 1) return;
			int64_t nf = 0;
			const float *od = views.f32(p_args[0], nf);
			int m = static_cast<int>(nf / 6);
			self->obs_boxes.resize(m);
			turn_fill_arr(self->obs_head, -1);
			self->obs_entries.clear();
			self->obs_entries.reserve(m * 4);
			for (int oi = 0; oi < m; ++oi) {
				const float *b = od + oi * 6;
				self->obs_boxes[oi] = { b[0], b[1], b[2], b[3], b[4], b[5] };
				int x0 = static_cast<int>(floorf((b[0] - b[2] - 16.0f) / kObsCellM));
				int x1 = static_cast<int>(floorf((b[0] + b[2] + 16.0f) / kObsCellM));
				int z0 = static_cast<int>(floorf((b[1] - b[3] - 16.0f) / kObsCellM));
				int z1 = static_cast<int>(floorf((b[1] + b[3] + 16.0f) / kObsCellM));
				for (int gz = z0; gz <= z1; ++gz) {
					for (int gx = x0; gx <= x1; ++gx) {
						int h = (((gx + 2048) * 73856093) ^ ((gz + 2048) * 19349663)) & TurnNative::kObsHashMask;
						int idx = static_cast<int>(self->obs_entries.size());
						self->obs_entries.push_back({ gx, gz, oi, self->obs_head[h] });
						self->obs_head[h] = idx;
					}
				}
			}
			break;
		}
		case M_FLOW_INIT_CARS: {
			// args: kind_counts (6), target_feeder_counts (5), car_static_f32 (31 floats/car)
			if (p_arg_count < 3) return;
			int64_t nkc = 0, ntf = 0, ncs = 0;
			const int32_t *kc = views.i32(p_args[0], nkc);
			const int32_t *tf = views.i32(p_args[1], ntf);
			const float *cs = views.f32(p_args[2], ncs);
			int n = static_cast<int>(ncs / 31);
			self->n_cars = n;
			self->n_lanes = static_cast<int>(ntf);
			self->target_feeder_counts.assign(tf, tf + ntf);

			for (int k = 0; k < TurnNative::kFlowKinds; ++k) {
				int cnt = k < nkc ? kc[k] : 0;
				self->mm_near_buf[k].resize(cnt * 20);
				self->mm_far_buf[k].resize(cnt * 20);
				if (cnt > 0) {
					memset(self->mm_near_buf[k].write_ptr(), 0, sizeof(float) * cnt * 20);
					memset(self->mm_far_buf[k].write_ptr(), 0, sizeof(float) * cnt * 20);
				}
			}
			self->mm_light_buf.resize(n * 4 * 16);
			if (n > 0) memset(self->mm_light_buf.write_ptr(), 0, sizeof(float) * n * 4 * 16);

			self->car_hx.resize(n); self->car_hz.resize(n); self->car_hy.resize(n); self->car_rad.resize(n);
			self->car_des_spd.resize(n); self->car_lat.resize(n); self->car_yoff.resize(n);
			self->car_dir.resize(n); self->car_bob_ph.resize(n);
			self->car_kind_idx.resize(n); self->car_lane.resize(n);
			self->car_paint_r.resize(n); self->car_paint_g.resize(n); self->car_paint_b.resize(n);
			self->light_f_sx.resize(n); self->light_r_sx.resize(n); self->light_s_sz.resize(n);
			self->light_f_lz.resize(n); self->light_r_lz.resize(n); self->light_s_lx.resize(n);
			self->light_cols.resize(n * 12);

			self->car_s.assign(n, 0.0f); self->car_spd.assign(n, 32.0f);
			self->car_lane_off.assign(n, 0.0f); self->car_lane_off_t.assign(n, 0.0f);
			self->car_dlat.assign(n, 0.0f); self->car_dlat_t.assign(n, 0.0f); self->car_dlat_v.assign(n, 0.0f);
			self->car_dy.assign(n, 0.0f); self->car_dy_t.assign(n, 0.0f); self->car_dy_v.assign(n, 0.0f);
			self->car_dhold.assign(n, 0.0f);
			self->car_av_t.assign(n, 0.0f); self->car_av_dur.assign(n, 2.8f);
			self->car_av_lat.assign(n, 0.0f); self->car_av_y.assign(n, 0.0f); self->car_av_cd.assign(n, 0.0f);
			self->car_av_cnt.assign(n, 0);
			self->car_av_act.assign(n, 0); self->car_dodge_used.assign(n, 0);
			self->car_is_loop.assign(n, 0); self->car_vis.assign(n, 1); self->car_tele.assign(n, 1);
			self->car_in_pinch.assign(n, 0); self->car_in_merge.assign(n, 0);
			self->car_is_dodging.assign(n, 0); self->car_close_ahead.assign(n, 0); self->car_special.assign(n, 0);

			self->car_px.assign(n, 0.0f); self->car_py.assign(n, 62.0f); self->car_pz.assign(n, 2016.0f);
			self->car_rxx.assign(n, 1.0f); self->car_rxz.assign(n, 0.0f); self->car_rzx.assign(n, 0.0f); self->car_rzz.assign(n, 1.0f);
			self->prev_vx.assign(n, 0.0f); self->prev_vz.assign(n, 0.0f); self->had_prev_v.assign(n, 0);
			self->car_cx.assign(n, 0); self->car_cz.assign(n, 0); self->car_h.assign(n, 0); self->hash_next.assign(n, -1);

			self->fut_stamp.assign(n, -1);
			self->fut_px.resize(n * 3); self->fut_py.resize(n * 3); self->fut_pz.resize(n * 3);
			self->fut_rxx.resize(n * 3); self->fut_rxz.resize(n * 3); self->fut_rzx.resize(n * 3); self->fut_rzz.resize(n * 3);

			self->gd_px.resize(n); self->gd_py.resize(n); self->gd_pz.resize(n);
			self->gd_fx.resize(n); self->gd_fz.resize(n); self->gd_s.resize(n); self->gd_spd.resize(n);
			self->gd_is_loop.resize(n);
			self->gd_step_counts.resize(15);

			for (int i = 0; i < n; ++i) {
				const float *c = cs + i * 31;
				self->car_hx[i] = c[0]; self->car_hz[i] = c[1]; self->car_hy[i] = c[2];
				self->car_rad[i] = sqrtf(c[0] * c[0] + c[1] * c[1]);
				self->car_des_spd[i] = c[3]; self->car_lat[i] = c[4]; self->car_yoff[i] = c[5];
				self->car_dir[i] = c[6]; self->car_bob_ph[i] = c[7];
				self->car_kind_idx[i] = clampi_c(static_cast<int>(c[8]), 0, TurnNative::kFlowKinds - 1);
				self->car_lane[i] = static_cast<int>(c[9]);
				self->car_paint_r[i] = c[10]; self->car_paint_g[i] = c[11]; self->car_paint_b[i] = c[12];
				self->light_f_sx[i] = c[13]; self->light_r_sx[i] = c[14]; self->light_s_sz[i] = c[15];
				self->light_f_lz[i] = c[16]; self->light_r_lz[i] = c[17]; self->light_s_lx[i] = c[18];
				memcpy(&self->light_cols[i * 12], c + 19, sizeof(float) * 12);
			}
			break;
		}
		case M_FLOW_SYNC_STATE: {
			// state_f32: 20 floats/car
			if (p_arg_count < 2) return;
			int64_t ns = 0;
			const float *st = views.f32(p_args[0], ns);
			float cur_time = static_cast<float>(arg_float(p_args[1]));
			int n = turn_min(self->n_cars, static_cast<int>(ns / 20));
			self->feeder_lanes.assign(self->n_lanes, {});
			self->loop_lanes.assign(self->n_lanes, {});
			for (int i = 0; i < n; ++i) {
				const float *s = st + i * 20;
				self->car_s[i] = s[0];
				self->car_spd[i] = s[1];
				self->car_is_loop[i] = s[2] > 0.5f ? 1 : 0;
				self->car_lane_off[i] = s[3];
				self->car_lane_off_t[i] = s[4];
				self->car_dlat[i] = s[5];
				self->car_dlat_t[i] = s[6];
				self->car_dlat_v[i] = s[7];
				self->car_dy[i] = s[8];
				self->car_dy_t[i] = s[9];
				self->car_dy_v[i] = s[10];
				self->car_dhold[i] = s[11];
				self->car_av_act[i] = s[12] > 0.5f ? 1 : 0;
				self->car_av_t[i] = s[13];
				self->car_av_dur[i] = s[14];
				self->car_av_lat[i] = s[15];
				self->car_av_y[i] = s[16];
				self->car_av_cd[i] = s[17];
				self->car_vis[i] = s[18] > 0.5f ? 1 : 0;
				self->car_tele[i] = s[19] > 0.5f ? 1 : 0;
				self->had_prev_v[i] = 0;
				int ln = clampi_c(self->car_lane[i], 0, self->n_lanes - 1);
				if (self->car_is_loop[i] != 0) self->loop_lanes[ln].push_back(i);
				else self->feeder_lanes[ln].push_back(i);
				self->refresh_one_car_pose(i, cur_time);
			}
			// Sync exported output arrays right away
			memcpy(self->gd_px.write_ptr(), self->car_px.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_py.write_ptr(), self->car_py.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_pz.write_ptr(), self->car_pz.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_fx.write_ptr(), self->car_rzx.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_fz.write_ptr(), self->car_rzz.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_s.write_ptr(), self->car_s.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_spd.write_ptr(), self->car_spd.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_is_loop.write_ptr(), self->car_is_loop.data(), sizeof(uint8_t) * self->n_cars);
			break;
		}
		case M_FLOW_STEP: {
			// args: (dt, time, pcar_idx, has_focus, focus_x, focus_z, has_cam, cam_pos_m, planes_f32, ext_cars_f32)
			if (p_arg_count < 10 || self->n_cars == 0) return;
			float dt = static_cast<float>(arg_float(p_args[0]));
			float time = static_cast<float>(arg_float(p_args[1]));
			int pcar_idx = static_cast<int>(arg_int(p_args[2]));
			bool has_focus = arg_bool(p_args[3]);
			float focus_x = static_cast<float>(arg_float(p_args[4]));
			float focus_z = static_cast<float>(arg_float(p_args[5]));
			bool has_cam = arg_bool(p_args[6]);
			Vec3f cam_pos_m = arg_v3(p_args[7]);
			int64_t npl = 0, nextf = 0;
			const float *planes = views.f32(p_args[8], npl);
			const float *ext_f = views.f32(p_args[9], nextf);
			int n_planes = static_cast<int>(npl / 4);
			self->ext_n = static_cast<int>(nextf / 13);
			if (self->ext_n > 0) self->ext_data.assign(ext_f, ext_f + self->ext_n * 13);
			else self->ext_data.clear();

			self->step_tick += 1;

			// 1) Lane car-following
			for (int li = 0; li < self->n_lanes; ++li) {
				self->step_lane_follow(self->feeder_lanes[li], self->f_len, dt, true, li);
			}
			for (int lj = 0; lj < self->n_lanes; ++lj) {
				self->step_lane_follow(self->loop_lanes[lj], self->l_len, dt, false, lj);
			}

			// 2) Local OBB avoidance + gentle lane overtakes
			self->step_local_avoidance(pcar_idx);
			if (time >= 1.5f) {
				int nbr_buf[128];
				for (int is_lp = 0; is_lp < 2; ++is_lp) {
					bool is_loop = (is_lp == 1);
					float span = is_loop ? self->l_len : self->f_len;
					float s_hi = span - (is_loop ? 90.0f : 120.0f);
					float s_lo = is_loop ? 90.0f : 40.0f;
					auto &lanes_arr = is_loop ? self->loop_lanes : self->feeder_lanes;
					for (int lane_i = 0; lane_i < self->n_lanes; ++lane_i) {
						auto &arr = lanes_arr[lane_i];
						int ln_sz = static_cast<int>(arr.size());
						if (ln_sz < 2) continue;
						int limit = is_loop ? ln_sz : (ln_sz - 1);
						for (int i = 0; i < limit; ++i) {
							int ci = arr[i];
							if (self->car_vis[ci] == 0 || self->car_is_dodging[ci] != 0 || ci == pcar_idx) continue;
							if (self->car_av_cnt[ci] >= kMaxAvoidsPerCar || self->car_av_cd[ci] > 0.0f) continue;
							float fs = self->car_s[ci];
							if (fs < s_lo || fs > s_hi) continue;
							int ai = arr[(i + 1) % ln_sz];
							if (self->car_des_spd[ci] <= self->car_des_spd[ai] + 0.4f) continue;
							float ds = self->car_s[ai] - fs;
							if (ds <= 0.0f) ds += span;
							if (ds - (self->car_hz[ci] + self->car_hz[ai]) > 28.0f) continue;
							if (fabsf(self->curv_at_fast(is_loop, fs)) > 0.008f) continue;
							int nbr_cnt = self->collect_flat_nbrs(ci, self->car_px[ci], self->car_pz[ci], 32.0f, 2, nbr_buf);
							const float lat_sides[2] = { 3.0f, -3.0f }; for (float lat_a : lat_sides) {
								if (lane_i == 0 && lat_a < 0.0f) continue;
								if (lane_i == self->n_lanes - 1 && lat_a > 0.0f) continue;
								// Verify 7 samples along 2.6s pure-lateral bump
								bool ok = true;
								float car_base_lat = self->car_lat[ci] + self->car_lane_off[ci] + self->car_dlat[ci];
								float car_base_y = self->car_yoff[ci] + self->car_dy[ci];
								for (int k = 0; k < 7 && ok; ++k) {
									float u = static_cast<float>(k) / 6.0f;
									float t_off = 2.6f * u;
									float sn = sinf(kPi * u);
									float bump = sn * sn;
									float s_a = fs + self->car_dir[ci] * self->car_spd[ci] * t_off;
									if (is_loop) s_a = fposmod_c(s_a, span);
									else if (s_a >= span) { ok = false; break; }
									Vec3f pt_a, ta;
									uint8_t dp, dm;
									self->sample_spline(is_loop, s_a, pt_a, ta, dp, dm);
									float rxa_x = -ta.z, rxa_z = ta.x;
									float rxa_l2 = rxa_x * rxa_x + rxa_z * rxa_z;
									float rza_x, rza_z;
									if (rxa_l2 < 1e-6f) { rxa_x = 1.0f; rxa_z = 0.0f; rza_x = self->car_dir[ci]; rza_z = 0.0f; }
									else { float inv = 1.0f / sqrtf(rxa_l2); rxa_x *= inv; rxa_z *= inv; rza_x = rxa_z * self->car_dir[ci]; rza_z = -rxa_x * self->car_dir[ci]; }
									float tot_lat_a = car_base_lat + lat_a * bump;
									float pax = pt_a.x + rxa_x * tot_lat_a;
									float pay = pt_a.y + car_base_y;
									float paz = pt_a.z + rxa_z * tot_lat_a;
									if (!self->is_pose_clear_of_obstacles(pax, pay, paz, -rza_z, rza_x, rza_x, rza_z, self->car_hx[ci], self->car_hz[ci], self->car_hy[ci], 1.2f)) {
										ok = false; break;
									}
									for (int ni = 0; ni < nbr_cnt; ++ni) {
										int j = nbr_buf[ni];
										bool oj_loop = self->car_is_loop[j] != 0;
										float ospan = oj_loop ? self->l_len : self->f_len;
										float sb = self->car_s[j] + self->car_dir[j] * self->car_spd[j] * t_off;
										sb = oj_loop ? fposmod_c(sb, ospan) : clampf_c(sb, 0.0f, ospan);
										Vec3f pt_b, tb;
										self->sample_spline(oj_loop, sb, pt_b, tb, dp, dm);
										float rxb_x = -tb.z, rxb_z = tb.x;
										float rxb_l2 = rxb_x * rxb_x + rxb_z * rxb_z;
										float rzb_x, rzb_z;
										if (rxb_l2 < 1e-6f) { rxb_x = 1.0f; rxb_z = 0.0f; rzb_x = self->car_dir[j]; rzb_z = 0.0f; }
										else { float inv = 1.0f / sqrtf(rxb_l2); rxb_x *= inv; rxb_z *= inv; rzb_x = rxb_z * self->car_dir[j]; rzb_z = -rxb_x * self->car_dir[j]; }
										float ob_lat = 0.0f, ob_y = 0.0f;
										if (self->car_av_act[j] != 0 && (self->car_av_t[j] + t_off) < self->car_av_dur[j]) {
											float uo = clampf_c((self->car_av_t[j] + t_off) / self->car_av_dur[j], 0.0f, 1.0f);
											float so = sinf(kPi * uo);
											ob_lat = self->car_av_lat[j] * so * so;
											ob_y = self->car_av_y[j] * so * so;
										}
										float tot_lat_b = self->car_lat[j] + self->car_lane_off[j] + self->car_dlat[j] + ob_lat;
										float pbx = pt_b.x + rxb_x * tot_lat_b;
										float pby = pt_b.y + self->car_yoff[j] + self->car_dy[j] + ob_y;
										float pbz = pt_b.z + rxb_z * tot_lat_b;
										if (fabsf(pax - pbx) > 28.0f || fabsf(paz - pbz) > 28.0f) continue;
										if ((pay - self->car_hy[ci] - (kCarPlayerHeadroomM + 0.5f) >= pby) || (pby - self->car_hy[j] - (kCarPlayerHeadroomM + 0.5f) >= pay)) continue;
										if (obb_overlaps_xz(pax, paz, -rza_z, rza_x, rza_x, rza_z, self->car_hx[ci], self->car_hz[ci],
												pbx, pbz, -rzb_z, rzb_x, rzb_x, rzb_z, self->car_hx[j], self->car_hz[j], 1.2f)) {
											ok = false; break;
										}
									}
								}
								if (ok) {
									self->car_av_act[ci] = 1;
									self->car_av_t[ci] = 0.0f;
									self->car_av_dur[ci] = 2.6f;
									self->car_av_lat[ci] = lat_a;
									self->car_av_y[ci] = 0.0f;
									self->car_av_cnt[ci] += 1;
									self->car_is_dodging[ci] = 1;
									self->car_special[ci] = 1;
									break;
								}
							}
						}
					}
				}
			}

			// 3) Advance s, dodge, and wrap handoff
			bool any_wrap = false;
			float lat_step_dt = 0.55f * dt;
			float ret_step_dt = 4.0f * dt;
			for (int ci = 0; ci < self->n_cars; ++ci) {
				bool is_l = self->car_is_loop[ci] != 0;
				float fs = self->car_s[ci] + self->car_dir[ci] * self->car_spd[ci] * dt;
				self->car_s[ci] = fs;
				if ((!is_l && fs >= self->f_len) || (is_l && fs >= self->l_len)) any_wrap = true;
				if (self->car_lane_off[ci] != self->car_lane_off_t[ci]) {
					self->car_lane_off[ci] = move_toward_c(self->car_lane_off[ci], self->car_lane_off_t[ci], lat_step_dt);
				}
				if (self->car_is_dodging[ci] != 0) {
					if (self->car_dhold[ci] > 0.0f) {
						self->car_dhold[ci] = turn_max(0.0f, self->car_dhold[ci] - dt);
					} else {
						if (self->car_dlat_t[ci] != 0.0f) self->car_dlat_t[ci] = move_toward_c(self->car_dlat_t[ci], 0.0f, ret_step_dt);
						if (self->car_dy_t[ci] != 0.0f) self->car_dy_t[ci] = move_toward_c(self->car_dy_t[ci], 0.0f, ret_step_dt);
					}
					if (self->car_dlat[ci] != 0.0f || self->car_dlat_t[ci] != 0.0f || self->car_dlat_v[ci] != 0.0f) {
						Vec2f st = step_dodge_axis_c(self->car_dlat[ci], self->car_dlat_v[ci], clampf_c(self->car_dlat_t[ci], -kMaxDodgeLatM, kMaxDodgeLatM), 5.5f, 24.0f, dt);
						self->car_dlat[ci] = clampf_c(st.x, -kMaxDodgeLatM, kMaxDodgeLatM);
						self->car_dlat_v[ci] = st.y;
					}
					if (self->car_dy[ci] != 0.0f || self->car_dy_t[ci] != 0.0f || self->car_dy_v[ci] != 0.0f) {
						Vec2f st = step_dodge_axis_c(self->car_dy[ci], self->car_dy_v[ci], clampf_c(self->car_dy_t[ci], kMinDodgeYM, kMaxDodgeYM), 11.5f, 42.0f, dt);
						self->car_dy[ci] = clampf_c(st.x, kMinDodgeYM, kMaxDodgeYM);
						self->car_dy_v[ci] = st.y;
					}
					if (self->car_av_act[ci] != 0) {
						self->car_av_t[ci] += dt;
						if (self->car_av_t[ci] >= self->car_av_dur[ci]) {
							self->car_av_act[ci] = 0; self->car_av_t[ci] = 0.0f;
							self->car_av_lat[ci] = 0.0f; self->car_av_y[ci] = 0.0f;
							self->car_av_cd[ci] = 16.0f;
						}
					}
					if (self->car_dhold[ci] <= 0.0f && fabsf(self->car_dlat[ci]) <= 0.04f && fabsf(self->car_dy[ci]) <= 0.04f &&
							fabsf(self->car_dlat_t[ci]) <= 0.04f && fabsf(self->car_dy_t[ci]) <= 0.04f && self->car_av_act[ci] == 0) {
						self->car_is_dodging[ci] = 0;
					}
				}
				if (self->car_av_cd[ci] > 0.0f) self->car_av_cd[ci] = turn_max(0.0f, self->car_av_cd[ci] - dt);
			}

			TurnVec<int> wrapped_list;
			if (any_wrap) {
				float ppos_mx = (pcar_idx >= 0 && pcar_idx < self->n_cars) ? self->car_px[pcar_idx] : 1e12f;
				float ppos_mz = (pcar_idx >= 0 && pcar_idx < self->n_cars) ? self->car_pz[pcar_idx] : 0.0f;
				for (int lane_i = 0; lane_i < self->n_lanes; ++lane_i) {
					auto &f_arr = self->feeder_lanes[lane_i];
					auto &l_arr = self->loop_lanes[lane_i];
					for (int fi = static_cast<int>(f_arr.size()) - 1; fi >= 0; --fi) {
						int fci = f_arr[fi];
						if (self->car_s[fci] >= self->f_len) {
							float dst_s = fposmod_c(self->loop_handoff_s + (self->car_s[fci] - self->f_len), self->l_len);
							self->car_s[fci] = dst_s;
							self->car_is_loop[fci] = 1;
							f_arr.erase(f_arr.begin() + fi);
							l_arr.push_back(fci);
							wrapped_list.push_back(fci);
						}
					}
					int target_fc = lane_i < static_cast<int>(self->target_feeder_counts.size()) ? self->target_feeder_counts[lane_i] : 30;
					for (int li = static_cast<int>(l_arr.size()) - 1; li >= 0; --li) {
						int lci = l_arr[li];
						if (self->car_s[lci] >= self->l_len) {
							float wrapped_s = fposmod_c(self->car_s[lci], self->l_len);
							float ddx = self->car_px[lci] - ppos_mx, ddz = self->car_pz[lci] - ppos_mz;
							bool near_player = (lci == pcar_idx) || (pcar_idx >= 0 && (ddx * ddx + ddz * ddz) < 240.0f * 240.0f);
							if (static_cast<int>(f_arr.size()) < target_fc && !near_player) {
								float tail_s = self->f_len;
								for (int fc_id : f_arr) tail_s = turn_min(tail_s, self->car_s[fc_id]);
								if (tail_s > 20.0f) {
									self->car_s[lci] = wrapped_s;
									self->car_is_loop[lci] = 0;
									l_arr.erase(l_arr.begin() + li);
									f_arr.push_back(lci);
									self->car_tele[lci] = 1;
									wrapped_list.push_back(lci);
									continue;
								}
							}
							self->car_s[lci] = wrapped_s;
							wrapped_list.push_back(lci);
						}
					}
				}
			}

			// 4) Fused spline evaluation + motion accel telemetry + near-focus list
			TurnVec<int> near_list;
			near_list.reserve(48);
			float dt_safe = turn_max(dt, 0.0001f);
			float inv_dt = 1.0f / dt_safe;
			bool has_dt = dt > 0.0001f;
			for (int ci = 0; ci < self->n_cars; ++ci) {
				float old_px = self->car_px[ci], old_pz = self->car_pz[ci];
				self->refresh_one_car_pose(ci, time);
				float dx_f = self->car_px[ci] - focus_x, dz_f = self->car_pz[ci] - focus_z;
				float d2_focus = dx_f * dx_f + dz_f * dz_f;
				bool need_motion = (!has_focus) || (d2_focus < 78400.0f) || (ci == pcar_idx);
				if (self->car_tele[ci] != 0) {
					self->had_prev_v[ci] = 0;
					self->car_tele[ci] = 0;
					if (need_motion) near_list.push_back(ci);
				} else if (need_motion) {
					near_list.push_back(ci);
					if (has_dt) {
						float vx_m = (self->car_px[ci] - old_px) * inv_dt;
						float vz_m = (self->car_pz[ci] - old_pz) * inv_dt;
						if (self->had_prev_v[ci] != 0) {
							float dvx = vx_m - self->prev_vx[ci], dvz = vz_m - self->prev_vz[ci];
							float acc = sqrtf(dvx * dvx + dvz * dvz) * inv_dt;
							if (acc > self->main_max_accel_mps2) self->main_max_accel_mps2 = acc;
						}
						self->prev_vx[ci] = vx_m;
						self->prev_vz[ci] = vz_m;
						self->had_prev_v[ci] = 1;
					}
				}
			}

			// 5) Advance injected external cars by dt & run residual overlap guard + audit
			for (int ei = 0; ei < self->ext_n; ++ei) {
				float *ed = &self->ext_data[ei * 13];
				ed[0] += ed[3] * dt;
				ed[1] += ed[4] * dt;
				ed[2] += ed[5] * dt;
			}
			self->resolve_residual_overlaps_and_audit(time, pcar_idx);

			// Copy flat pose arrays for zero-copy GDScript reads
			memcpy(self->gd_px.write_ptr(), self->car_px.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_py.write_ptr(), self->car_py.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_pz.write_ptr(), self->car_pz.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_fx.write_ptr(), self->car_rzx.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_fz.write_ptr(), self->car_rzz.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_s.write_ptr(), self->car_s.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_spd.write_ptr(), self->car_spd.data(), sizeof(float) * self->n_cars);
			memcpy(self->gd_is_loop.write_ptr(), self->car_is_loop.data(), sizeof(uint8_t) * self->n_cars);

			self->gd_near_indices.resize(static_cast<int64_t>(near_list.size()));
			if (!near_list.empty()) {
				memcpy(self->gd_near_indices.write_ptr(), near_list.data(), sizeof(int32_t) * near_list.size());
			}
			self->gd_wrapped_indices.resize(static_cast<int64_t>(wrapped_list.size()));
			if (!wrapped_list.empty()) {
				memcpy(self->gd_wrapped_indices.write_ptr(), wrapped_list.data(), sizeof(int32_t) * wrapped_list.size());
			}

			// 6) Pack all 13 MultiMesh buffers with exact 6-plane frustum culling!
			int32_t *cnt_ptr = self->gd_step_counts.write_ptr();
			self->pack_flow_multimeshes(has_cam, cam_pos_m, planes, n_planes, pcar_idx, cnt_ptr);
			cnt_ptr[13] = wrapped_list.empty() ? 0 : 1;
			cnt_ptr[14] = self->collision_count;
			g_api.var_from_i32(r_return, &self->gd_step_counts.raw);
			break;
		}
		case M_FLOW_GET_NEAR_BUF: {
			int ki = clampi_c(static_cast<int>(arg_int(p_args[0])), 0, TurnNative::kFlowKinds - 1);
			g_api.var_from_f32(r_return, &self->mm_near_buf[ki].raw);
			break;
		}
		case M_FLOW_GET_FAR_BUF: {
			int ki = clampi_c(static_cast<int>(arg_int(p_args[0])), 0, TurnNative::kFlowKinds - 1);
			g_api.var_from_f32(r_return, &self->mm_far_buf[ki].raw);
			break;
		}
		case M_FLOW_GET_LIGHT_BUF:
			g_api.var_from_f32(r_return, &self->mm_light_buf.raw);
			break;
		case M_FLOW_GET_PX:
			g_api.var_from_f32(r_return, &self->gd_px.raw);
			break;
		case M_FLOW_GET_PY:
			g_api.var_from_f32(r_return, &self->gd_py.raw);
			break;
		case M_FLOW_GET_PZ:
			g_api.var_from_f32(r_return, &self->gd_pz.raw);
			break;
		case M_FLOW_GET_FX:
			g_api.var_from_f32(r_return, &self->gd_fx.raw);
			break;
		case M_FLOW_GET_FZ:
			g_api.var_from_f32(r_return, &self->gd_fz.raw);
			break;
		case M_FLOW_GET_S:
			g_api.var_from_f32(r_return, &self->gd_s.raw);
			break;
		case M_FLOW_GET_SPD:
			g_api.var_from_f32(r_return, &self->gd_spd.raw);
			break;
		case M_FLOW_GET_IS_LOOP:
			g_api.var_from_u8(r_return, &self->gd_is_loop.raw);
			break;
		case M_FLOW_GET_NEAR_INDICES:
			g_api.var_from_i32(r_return, &self->gd_near_indices.raw);
			break;
		case M_FLOW_GET_WRAPPED_INDICES:
			g_api.var_from_i32(r_return, &self->gd_wrapped_indices.raw);
			break;
		case M_FLOW_GET_TELEMETRY: {
			int max_av = 0, dodge_n = 0;
			for (int i = 0; i < self->n_cars; ++i) {
				if (self->car_av_cnt[i] > max_av) max_av = self->car_av_cnt[i];
				if (self->car_dodge_used[i] != 0) dodge_n += 1;
			}
			Vec4f tel{ static_cast<float>(self->collision_count), self->main_max_accel_mps2, static_cast<float>(max_av), static_cast<float>(dodge_n) };
			g_api.var_from_v4(r_return, &tel);
			break;
		}
		case M_FLOW_RESET_TELEMETRY: {
			self->collision_count = 0;
			self->main_max_accel_mps2 = 0.0f;
			break;
		}
		case M_FLOW_SET_LOD_DISTS: {
			if (p_arg_count >= 2) {
				float nd = static_cast<float>(arg_float(p_args[0]));
				float ld = static_cast<float>(arg_float(p_args[1]));
				self->flow_near_d2 = nd * nd;
				self->flow_light_d2 = ld * ld;
			}
			bool ok_lod = true;
			g_api.var_from_bool(r_return, &ok_lod);
			break;
		}
		case M_AMBIENT_INIT: {
			// args: lut_sizes (PackedInt32Array), lut_flat (PackedFloat32Array: 5 floats/pt), kind_counts (PackedInt32Array), car_flat (PackedFloat32Array: 9 floats/car)
			if (p_arg_count < 4) return;
			int64_t nls = 0, nlf = 0, nkc = 0, ncf = 0;
			const int32_t *lsz = views.i32(p_args[0], nls);
			const float *lfl = views.f32(p_args[1], nlf);
			const int32_t *kc = views.i32(p_args[2], nkc);
			const float *cfl = views.f32(p_args[3], ncf);

			self->amb_luts.resize(nls);
			int off = 0;
			for (int r = 0; r < nls; ++r) {
				int cnt = lsz[r];
				auto &lut = self->amb_luts[r];
				lut.px.resize(cnt); lut.py.resize(cnt); lut.pz.resize(cnt);
				lut.rx.resize(cnt); lut.rz.resize(cnt);
				lut.max_i = turn_max(0, cnt - 2);
				for (int i = 0; i < cnt && (off + 5) <= nlf; ++i, off += 5) {
					lut.px[i] = lfl[off + 0]; lut.py[i] = lfl[off + 1]; lut.pz[i] = lfl[off + 2];
					lut.rx[i] = lfl[off + 3]; lut.rz[i] = lfl[off + 4];
				}
			}
			self->amb_kind_n = turn_min(static_cast<int>(nkc), TurnNative::kAmbMaxKinds);
			self->gd_amb_counts.resize(self->amb_kind_n);
			int coff = 0;
			for (int k = 0; k < self->amb_kind_n; ++k) {
				int cnt = kc[k];
				auto &g = self->amb_groups[k];
				g.count = cnt;
				g.lut_idx.resize(cnt); g.length.resize(cnt); g.s.resize(cnt); g.spd.resize(cnt);
				g.lane_u.resize(cnt); g.y_u.resize(cnt); g.phase.resize(cnt); g.bob_u.resize(cnt); g.rand_a.resize(cnt);
				g.buf.resize(cnt * 16);
				if (cnt > 0) memset(g.buf.write_ptr(), 0, sizeof(float) * cnt * 16);
				for (int i = 0; i < cnt && (coff + 9) <= ncf; ++i, coff += 9) {
					g.lut_idx[i] = static_cast<int>(cfl[coff + 0]);
					g.length[i] = cfl[coff + 1];
					g.s[i] = cfl[coff + 2];
					g.spd[i] = cfl[coff + 3];
					g.lane_u[i] = cfl[coff + 4];
					g.y_u[i] = cfl[coff + 5];
					g.phase[i] = cfl[coff + 6];
					g.bob_u[i] = cfl[coff + 7];
					g.rand_a[i] = cfl[coff + 8];
				}
			}
			break;
		}
		case M_AMBIENT_STEP: {
			// args: (step, time, lut_inv_step, has_cam, planes_f32)
			if (p_arg_count < 5 || self->amb_kind_n == 0) return;
			float step = static_cast<float>(arg_float(p_args[0]));
			float time = static_cast<float>(arg_float(p_args[1]));
			float lut_inv_step = static_cast<float>(arg_float(p_args[2]));
			bool has_cam = arg_bool(p_args[3]);
			int64_t npl = 0;
			const float *planes = views.f32(p_args[4], npl);
			int n_planes = static_cast<int>(npl / 4);
			float t_bob = time * 1.3f;
			int32_t *out_cnts = self->gd_amb_counts.write_ptr();
			constexpr float kAmbRadW = 20.0f * kU;

			for (int k = 0; k < self->amb_kind_n; ++k) {
				auto &g = self->amb_groups[k];
				if (g.count <= 0) {
					out_cnts[k] = 0;
					continue;
				}
				float *dst = g.buf.write_ptr();
				int vis = 0;
				for (int i = 0; i < g.count; ++i) {
					float len = g.length[i];
					if (len <= 0.01f) continue;
					float s = fposmod_c(g.s[i] + g.spd[i] * step, len);
					g.s[i] = s;
					int ridx = g.lut_idx[i];
					if (ridx < 0 || ridx >= static_cast<int>(self->amb_luts.size())) continue;
					const auto &lut = self->amb_luts[ridx];
					float d = s * lut_inv_step;
					int i0 = turn_min(static_cast<int>(d), lut.max_i);
					float f = d - static_cast<float>(i0);
					float rx = lut.rx[i0] + (lut.rx[i0 + 1] - lut.rx[i0]) * f;
					float rz = lut.rz[i0] + (lut.rz[i0 + 1] - lut.rz[i0]) * f;
					float lane_u = g.lane_u[i];
					float ox = lut.px[i0] + (lut.px[i0 + 1] - lut.px[i0]) * f + rx * lane_u;
					float oy = lut.py[i0] + (lut.py[i0 + 1] - lut.py[i0]) * f + g.y_u[i] + sinf(t_bob + g.phase[i]) * g.bob_u[i];
					float oz = lut.pz[i0] + (lut.pz[i0 + 1] - lut.pz[i0]) * f + rz * lane_u;
					if (has_cam && n_planes > 0 && !sphere_in_frustum(ox, oy, oz, kAmbRadW, planes, n_planes)) {
						continue;
					}
					float rxu = rx * kU, rzu = rz * kU;
					float *b = dst + vis * 16;
					b[0] = rxu; b[1] = 0.0f; b[2] = -rzu; b[3] = ox;
					b[4] = 0.0f; b[5] = kU;  b[6] = 0.0f; b[7] = oy;
					b[8] = rzu; b[9] = 0.0f; b[10] = rxu; b[11] = oz;
					b[12] = 1.0f; b[13] = 1.0f; b[14] = 1.0f; b[15] = g.rand_a[i];
					vis += 1;
				}
				out_cnts[k] = vis;
			}
			g_api.var_from_i32(r_return, &self->gd_amb_counts.raw);
			break;
		}
		case M_AMBIENT_GET_BUF: {
			int ki = clampi_c(static_cast<int>(arg_int(p_args[0])), 0, TurnNative::kAmbMaxKinds - 1);
			g_api.var_from_f32(r_return, &self->amb_groups[ki].buf.raw);
			break;
		}
		case M_NEAREST_ON_SEG_PARTS: {
			if (p_arg_count < 3) return;
			Vec3f s0 = arg_v3(p_args[0]);
			Vec3f s1 = arg_v3(p_args[1]);
			int64_t np = 0;
			const float *pf = views.f32(p_args[2], np);
			int count = static_cast<int>(np / 8);
			Vec3f best_pt = s0;
			float best_d = 1e9f;
			for (int i = 0; i < count; ++i) {
				const float *p = pf + i * 8;
				Vec3f c0;
				float d = sqrtf(seg_seg_dist_sq_c(s0, s1, { p[0], p[1], p[2] }, { p[3], p[4], p[5] }, &c0)) - p[6];
				if (d < best_d) {
					best_d = d;
					best_pt = c0;
				}
			}
			Vec4f out{ best_pt.x, best_pt.y, best_pt.z, best_d };
			g_api.var_from_v4(r_return, &out);
			break;
		}
		case M_SELF_SWEEP_HIT: {
			if (p_arg_count < 7) return;
			Vec3f s0 = arg_v3(p_args[0]);
			Vec3f s1 = arg_v3(p_args[1]);
			Vec3f pre = arg_v3(p_args[2]);
			Vec3f post = arg_v3(p_args[3]);
			int64_t np = 0;
			const float *pf = views.f32(p_args[4], np);
			float blade_r = static_cast<float>(arg_float(p_args[5]));
			float hit_clear = static_cast<float>(arg_float(p_args[6]));
			int count = static_cast<int>(np / 8);
			Vec3f span{ post.x - pre.x, post.y - pre.y, post.z - pre.z };
			GDExtensionBool hit = 0;
			for (int i = 0; i < count && !hit; ++i) {
				const float *p = pf + i * 8;
				if (p[7] > 0.5f) continue; // skip arm/hand/finger
				Vec3f pa{ p[0], p[1], p[2] }, pb{ p[3], p[4], p[5] };
				float thr = p[6] + blade_r - hit_clear;
				if (thr <= 0.0f) continue;
				float thr2 = thr * thr;
				for (int k = 0; k < 5; ++k) {
					float f = static_cast<float>(k) * 0.25f;
					Vec3f off{ pre.x + span.x * f, pre.y + span.y * f, pre.z + span.z * f };
					float d2 = seg_seg_dist_sq_c({ s0.x + off.x, s0.y + off.y, s0.z + off.z },
							{ s1.x + off.x, s1.y + off.y, s1.z + off.z }, pa, pb);
					if (d2 <= thr2) {
						hit = 1;
						break;
					}
				}
			}
			g_api.var_from_bool(r_return, &hit);
			break;
		}
		case M_BLADES_NEAR_SWEPT: {
			if (p_arg_count < 9) return;
			Vec3f a00 = arg_v3(p_args[0]), a01 = arg_v3(p_args[1]), a10 = arg_v3(p_args[2]), a11 = arg_v3(p_args[3]);
			Vec3f b00 = arg_v3(p_args[4]), b01 = arg_v3(p_args[5]), b10 = arg_v3(p_args[6]), b11 = arg_v3(p_args[7]);
			float max_d = static_cast<float>(arg_float(p_args[8]));
			float max_d2 = max_d * max_d;
			GDExtensionBool near_hit = (
					seg_seg_dist_sq_c(a10, a11, b10, b11) <= max_d2 ||
					seg_seg_dist_sq_c(a00, a01, b00, b01) <= max_d2 ||
					seg_seg_dist_sq_c(a00, a01, b10, b11) <= max_d2 ||
					seg_seg_dist_sq_c(a10, a11, b00, b01) <= max_d2) ? 1 : 0;
			g_api.var_from_bool(r_return, &near_hit);
			break;
		}
		case M_LOS_BLOCKED_2D: {
			if (p_arg_count < 5) return;
			float ax = static_cast<float>(arg_float(p_args[0]));
			float az = static_cast<float>(arg_float(p_args[1]));
			float bx = static_cast<float>(arg_float(p_args[2]));
			float bz = static_cast<float>(arg_float(p_args[3]));
			int64_t nw = 0;
			const float *wf = views.f32(p_args[4], nw);
			int count = static_cast<int>(nw / 4);
			float min_x = turn_min(ax, bx), max_x = turn_max(ax, bx);
			float min_z = turn_min(az, bz), max_z = turn_max(az, bz);
			float rx = bx - ax, rz = bz - az;
			GDExtensionBool blocked = 0;
			for (int i = 0; i < count; ++i) {
				const float *w = wf + i * 4;
				float cx = w[0], cz = w[1], dx = w[2], dz = w[3];
				if (turn_max(cx, dx) < min_x || turn_min(cx, dx) > max_x || turn_max(cz, dz) < min_z || turn_min(cz, dz) > max_z) continue;
				float sx = dx - cx, sz = dz - cz;
				float denom = rx * sz - rz * sx;
				if (fabsf(denom) < 1e-6f) continue;
				float qx = cx - ax, qz = cz - az;
				float t = (qx * sz - qz * sx) / denom;
				if (t <= 0.001f || t >= 0.999f) continue;
				float u = (qx * rz - qz * rx) / denom;
				if (u > 0.001f && u < 0.999f) {
					blocked = 1;
					break;
				}
			}
			g_api.var_from_bool(r_return, &blocked);
			break;
		}
		case M_WELD_MESH_INDICES: {
			if (p_arg_count < 4) return;
			int64_t nv = 0, nn = 0, ni = 0;
			const Vec3f *verts = views.v3(p_args[0], nv);
			const Vec3f *norms = views.v3(p_args[1], nn);
			const int32_t *idx_in = views.i32(p_args[2], ni);
			int grid = turn_max(4, turn_min(512, static_cast<int>(arg_int(p_args[3]))));
			float min_cell = (p_arg_count >= 5) ? static_cast<float>(arg_float(p_args[4])) : 0.0f;
			GdInt32Array out_arr;
			if (!verts || nv <= 0 || (!idx_in && (nv % 3 != 0))) {
				g_api.var_from_i32(r_return, &out_arr.raw);
				break;
			}
			Vec3f bmin = verts[0], bmax = verts[0];
			for (int64_t i = 1; i < nv; ++i) {
				bmin.x = turn_min(bmin.x, verts[i].x); bmax.x = turn_max(bmax.x, verts[i].x);
				bmin.y = turn_min(bmin.y, verts[i].y); bmax.y = turn_max(bmax.y, verts[i].y);
				bmin.z = turn_min(bmin.z, verts[i].z); bmax.z = turn_max(bmax.z, verts[i].z);
			}
			float dx = turn_max(bmax.x - bmin.x, 1e-5f);
			float dy = turn_max(bmax.y - bmin.y, 1e-5f);
			float dz = turn_max(bmax.z - bmin.z, 1e-5f);
			float diag = sqrtf(dx * dx + dy * dy + dz * dz);
			float cell = turn_max(diag / static_cast<float>(grid), turn_max(min_cell, 1e-5f));
			float inv_cell = 1.0f / cell;

			int cap = 1;
			while (cap < static_cast<int>(nv) * 2) cap <<= 1;
			TurnVec<uint64_t> keys(cap, ~0ULL);
			TurnVec<int32_t> vals(cap, -1);
			TurnVec<int32_t> remap(nv);
			const int mask = cap - 1;
			for (int64_t i = 0; i < nv; ++i) {
				uint64_t gx = static_cast<uint64_t>(turn_max(0, static_cast<int>((verts[i].x - bmin.x) * inv_cell))) & 0x7FFULL;
				uint64_t gy = static_cast<uint64_t>(turn_max(0, static_cast<int>((verts[i].y - bmin.y) * inv_cell))) & 0x7FFULL;
				uint64_t gz = static_cast<uint64_t>(turn_max(0, static_cast<int>((verts[i].z - bmin.z) * inv_cell))) & 0x7FFULL;
				uint64_t oct = 0;
				if (norms && nn == nv) {
					oct = (norms[i].x >= 0.0f ? 1ULL : 0ULL) | (norms[i].y >= 0.0f ? 2ULL : 0ULL) | (norms[i].z >= 0.0f ? 4ULL : 0ULL);
				}
				uint64_t key = (oct << 36) | (gx << 24) | (gy << 12) | gz;
				if (key == ~0ULL) key = ~1ULL;
				int slot = static_cast<int>((key * 11400714819323198485ULL) >> 32) & mask;
				while (keys[slot] != ~0ULL && keys[slot] != key) {
					slot = (slot + 1) & mask;
				}
				if (keys[slot] == ~0ULL) {
					keys[slot] = key;
					vals[slot] = static_cast<int32_t>(i);
				}
				remap[i] = vals[slot];
			}

			int64_t tri_cnt = (idx_in && ni >= 3) ? (ni / 3) : (nv / 3);
			TurnVec<int32_t> tmp;
			tmp.reserve(static_cast<size_t>(tri_cnt * 3));
			for (int64_t t = 0; t < tri_cnt; ++t) {
				int32_t i0 = idx_in ? idx_in[t * 3 + 0] : static_cast<int32_t>(t * 3 + 0);
				int32_t i1 = idx_in ? idx_in[t * 3 + 1] : static_cast<int32_t>(t * 3 + 1);
				int32_t i2 = idx_in ? idx_in[t * 3 + 2] : static_cast<int32_t>(t * 3 + 2);
				if (i0 < 0 || i0 >= nv || i1 < 0 || i1 >= nv || i2 < 0 || i2 >= nv) continue;
				int32_t a = remap[i0], b = remap[i1], c = remap[i2];
				if (a == b || b == c || a == c) continue;
				tmp.push_back(a);
				tmp.push_back(b);
				tmp.push_back(c);
			}
			if (tmp.empty() && tri_cnt > 0) {
				int32_t i0 = idx_in ? idx_in[0] : 0;
				int32_t i1 = idx_in ? idx_in[1] : 1;
				int32_t i2 = idx_in ? idx_in[2] : 2;
				if (i0 >= 0 && i0 < nv && i1 >= 0 && i1 < nv && i2 >= 0 && i2 < nv) {
					tmp.push_back(i0); tmp.push_back(i1); tmp.push_back(i2);
				}
			}
			out_arr.resize(static_cast<int64_t>(tmp.size()));
			if (!tmp.empty()) {
				memcpy(out_arr.write_ptr(), tmp.data(), tmp.size() * sizeof(int32_t));
			}
			g_api.var_from_i32(r_return, &out_arr.raw);
			break;
		}
		case M_BAKE_SKY_PANO: {
			if (p_arg_count < 3) return;
			int w = turn_max(8, turn_min(2048, static_cast<int>(arg_int(p_args[0]))));
			int h = turn_max(4, turn_min(1024, static_cast<int>(arg_int(p_args[1]))));
			int64_t np = 0;
			const float *params = views.f32(p_args[2], np);
			GdByteArray bytes;
			bytes.resize(static_cast<int64_t>(w) * static_cast<int64_t>(h) * 12);
			float *dst = reinterpret_cast<float *>(bytes.write_ptr());
			if (dst) {
				bake_rooftop_sky_rgb32f(w, h, params, np, dst);
			}
			g_api.var_from_u8(r_return, &bytes.raw);
			break;
		}
		case M_SOLVE_MOVE_AABB: {
			if (p_arg_count < 6) return;
			Vec3f from_p = arg_v3(p_args[0]);
			Vec3f target_p = arg_v3(p_args[1]);
			int64_t ns = 0;
			const float *sf = views.f32(p_args[2], ns);
			float radius = static_cast<float>(arg_float(p_args[3]));
			float height = static_cast<float>(arg_float(p_args[4]));
			float step_up = static_cast<float>(arg_float(p_args[5]));
			int count = static_cast<int>(ns / 6);
			constexpr float kEps = 0.025f;
			constexpr float kSkin = 0.002f;
			float r2 = radius * radius;

			// Broadphase filter: collect only boxes near sweep AABB
			float sw_min_x = turn_min(from_p.x, target_p.x) - radius - 2.0f;
			float sw_max_x = turn_max(from_p.x, target_p.x) + radius + 2.0f;
			float sw_min_z = turn_min(from_p.z, target_p.z) - radius - 2.0f;
			float sw_max_z = turn_max(from_p.z, target_p.z) + radius + 2.0f;
			int act_idx[256];
			int act_n = 0;
			for (int i = 0; i < count; ++i) {
				const float *b = sf + i * 6;
				if (b[3] <= b[0] || b[4] <= b[1] || b[5] <= b[2]) continue;
				if (b[3] < sw_min_x || b[0] > sw_max_x || b[5] < sw_min_z || b[2] > sw_max_z) continue;
				if (act_n < 256) act_idx[act_n++] = i;
			}

			auto foot_overlaps = [&](const float *b, Vec3f p) -> bool {
				float dx = p.x - clampf_c(p.x, b[0], b[3]);
				float dz = p.z - clampf_c(p.z, b[2], b[5]);
				return dx * dx + dz * dz < r2;
			};
			auto body_clear = [&](Vec3f p) -> bool {
				for (int k = 0; k < act_n; ++k) {
					const float *b = sf + act_idx[k] * 6;
					if (p.y + height <= b[1] + kEps || p.y >= b[4] - kEps) continue;
					if (foot_overlaps(b, p)) return false;
				}
				return true;
			};

			Vec3f pos = from_p;
			// 1. Vertical clip
			if (fabsf(pos.y - target_p.y) > 1e-5f) {
				float y = target_p.y;
				bool rising = target_p.y > pos.y;
				for (int k = 0; k < act_n; ++k) {
					const float *b = sf + act_idx[k] * 6;
					if (!foot_overlaps(b, pos)) continue;
					if (rising) {
						float head_lim = b[1] - height;
						if (pos.y <= head_lim + kEps && y > head_lim) y = turn_min(y, head_lim);
					} else {
						if (pos.y >= b[4] - kEps && y < b[4]) y = turn_max(y, b[4]);
					}
				}
				if (!rising) {
					for (int k = 0; k < act_n; ++k) {
						const float *b = sf + act_idx[k] * 6;
						if (!foot_overlaps(b, pos)) continue;
						float embed = b[4] - y;
						if (embed > kEps && embed <= step_up && pos.y >= b[1] - kEps) y = b[4];
					}
				}
				pos.y = y;
			}

			// 2. Horizontal substeps + step-up
			float fx = target_p.x - pos.x, fz = target_p.z - pos.z;
			float flat_len = sqrtf(fx * fx + fz * fz);
			int steps = turn_max(1, static_cast<int>(ceilf(flat_len / 0.25f)));
			float dx_s = fx / static_cast<float>(steps), dz_s = fz / static_cast<float>(steps);
			for (int s = 0; s < steps; ++s) {
				Vec3f next{ pos.x + dx_s, pos.y, pos.z + dz_s };
				if (body_clear(next)) { pos = next; continue; }
				Vec3f nx{ pos.x + dx_s, pos.y, pos.z };
				if (body_clear(nx)) pos = nx;
				Vec3f nz{ pos.x, pos.y, pos.z + dz_s };
				if (body_clear(nz)) { pos = nz; continue; }
				// Step-up check
				Vec3f goal{ pos.x + dx_s, pos.y, pos.z + dz_s };
				float need_y = -1e20f;
				for (int k = 0; k < act_n; ++k) {
					const float *b = sf + act_idx[k] * 6;
					if (goal.y >= b[4] - kEps || goal.y + height <= b[1]) continue;
					if (foot_overlaps(b, goal)) need_y = turn_max(need_y, b[4]);
				}
				if (need_y > -1e19f && (need_y - pos.y) <= step_up) {
					Vec3f up{ pos.x, need_y, pos.z };
					Vec3f fwd{ pos.x + dx_s, need_y, pos.z + dz_s };
					if (body_clear(up) && body_clear(fwd)) pos = fwd;
				}
			}

			// 3. Depenetrate (up to 4 passes)
			for (int pass = 0; pass < 4; ++pass) {
				Vec3f best_push{ 0.0f, 0.0f, 0.0f };
				float best_cost = 1e20f;
				bool hit = false;
				for (int k = 0; k < act_n; ++k) {
					const float *b = sf + act_idx[k] * 6;
					float dx = pos.x - clampf_c(pos.x, b[0], b[3]);
					float dz = pos.z - clampf_c(pos.z, b[2], b[5]);
					float d2 = dx * dx + dz * dz;
					if (d2 >= r2 || radius - sqrtf(turn_max(d2, 0.0f)) <= kSkin) continue;
					if (pos.y + height <= b[1] + kEps || pos.y >= b[4] - kEps) continue;
					hit = true;
					// Candidate 1: up
					float up_cost = b[4] - pos.y;
					Vec3f c_vec{ 0.0f, up_cost, 0.0f };
					float c_cost = up_cost;
					// Candidate 2: down
					float down_y = b[1] - height;
					float down_cost = (pos.y - down_y) + 0.5f;
					if (down_cost < c_cost) { c_cost = down_cost; c_vec = { 0.0f, -(pos.y - down_y), 0.0f }; }
					// Candidate 3: horizontal
					float overlap = radius - sqrtf(turn_max(d2, 0.0f));
					if (d2 < 1e-8f) {
						float left = pos.x - b[0], right = b[3] - pos.x, back = pos.z - b[2], front = b[5] - pos.z;
						float m = turn_min(turn_min(left, right), turn_min(back, front));
						float h_cost = m + radius + 250.0f;
						if (h_cost < c_cost) {
							c_cost = h_cost;
							if (m == left) c_vec = { -left - radius, 0.0f, 0.0f };
							else if (m == right) c_vec = { right + radius, 0.0f, 0.0f };
							else if (m == back) c_vec = { 0.0f, 0.0f, -back - radius };
							else c_vec = { 0.0f, 0.0f, front + radius };
						}
					} else {
						if (overlap < c_cost) {
							float inv = 1.0f / sqrtf(d2);
							c_cost = overlap;
							c_vec = { dx * inv * overlap, 0.0f, dz * inv * overlap };
						}
					}
					if (c_cost < best_cost) {
						best_cost = c_cost;
						best_push = c_vec;
					}
				}
				if (!hit || (best_push.x * best_push.x + best_push.y * best_push.y + best_push.z * best_push.z) < kSkin * kSkin) break;
				pos.x += best_push.x; pos.y += best_push.y; pos.z += best_push.z;
			}
			g_api.var_from_v3(r_return, &pos);
			break;
		}
	}
}

// ============================================================================
// Class Registration Boilerplate
// ============================================================================

static GDExtensionObjectPtr create_turn_native(void * /*p_class_userdata*/, GDExtensionBool /*p_notify_postinitialize*/) {
	GDExtensionObjectPtr obj = g_api.construct_obj3(&g_api.sn_RefCounted);
	void *mem = g_api.mem_alloc2(sizeof(TurnNative), 0);
	auto *inst = new (mem, TurnPlacementTag{}) TurnNative();
	g_api.obj_set_inst(obj, &g_api.sn_TurnNative, inst);
	return obj;
}

static void free_turn_native(void * /*p_class_userdata*/, GDExtensionClassInstancePtr p_instance) {
	if (!p_instance) return;
	auto *inst = static_cast<TurnNative *>(p_instance);
	inst->~TurnNative();
	g_api.mem_free2(inst, 0);
}

static void register_vararg_method(const char *name, MethodId id, GDExtensionVariantType ret_type) {
	OpaqueBytes8 sn_method{};
	OpaqueBytes8 sn_empty{};
	OpaqueBytes8 str_empty{};
	g_api.sn_new_latin1(&sn_method, name, 1);
	g_api.sn_new_latin1(&sn_empty, "", 1);
	GDExtensionPtrConstructor str_ctor = g_api.get_ptr_ctor(GDEXTENSION_VARIANT_TYPE_STRING, 0);
	str_ctor(&str_empty, nullptr);

	GDExtensionPropertyInfo ret_info{};
	ret_info.type = ret_type;
	ret_info.name = &sn_empty;
	ret_info.class_name = &sn_empty;
	ret_info.hint = 0;
	ret_info.hint_string = &str_empty;
	ret_info.usage = 6; // PROPERTY_USAGE_DEFAULT

	GDExtensionClassMethodInfo mi{};
	mi.name = &sn_method;
	mi.method_userdata = reinterpret_cast<void *>(static_cast<intptr_t>(id));
	mi.call_func = dispatch_method;
	mi.ptrcall_func = nullptr;
	mi.method_flags = GDEXTENSION_METHOD_FLAG_NORMAL | GDEXTENSION_METHOD_FLAG_VARARG;
	mi.has_return_value = (ret_type != GDEXTENSION_VARIANT_TYPE_BOOL) ? 1 : 0;
	mi.return_value_info = &ret_info;
	mi.return_value_metadata = GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
	mi.argument_count = 0;
	mi.arguments_info = nullptr;
	mi.arguments_metadata = nullptr;
	mi.default_argument_count = 0;
	mi.default_arguments = nullptr;

	g_api.reg_method(g_api.library, &g_api.sn_TurnNative, &mi);

	GDExtensionPtrDestructor str_dtor = g_api.get_ptr_dtor(GDEXTENSION_VARIANT_TYPE_STRING);
	str_dtor(&str_empty);
}

static void initialize_turn_native(void * /*p_userdata*/, GDExtensionInitializationLevel p_level) {
	if (p_level != GDEXTENSION_INITIALIZATION_SCENE) return;

	g_api.sn_new_latin1(&g_api.sn_RefCounted, "RefCounted", 1);
	g_api.sn_new_latin1(&g_api.sn_TurnNative, "TurnNative", 1);

	GDExtensionClassCreationInfo6 ci{};
	ci.is_virtual = 0;
	ci.is_abstract = 0;
	ci.is_exposed = 1;
	ci.is_runtime = 0;
	ci.create_instance_func = create_turn_native;
	ci.free_instance_func = free_turn_native;
	g_api.reg_class6(g_api.library, &g_api.sn_TurnNative, &g_api.sn_RefCounted, &ci);

	register_vararg_method("cull_aabbs", M_CULL_AABBS, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	register_vararg_method("cull_spheres", M_CULL_SPHERES, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	register_vararg_method("flow_init_paths", M_FLOW_INIT_PATHS, GDEXTENSION_VARIANT_TYPE_BOOL);
	register_vararg_method("flow_init_obstacles", M_FLOW_INIT_OBSTACLES, GDEXTENSION_VARIANT_TYPE_BOOL);
	register_vararg_method("flow_init_cars", M_FLOW_INIT_CARS, GDEXTENSION_VARIANT_TYPE_BOOL);
	register_vararg_method("flow_sync_state", M_FLOW_SYNC_STATE, GDEXTENSION_VARIANT_TYPE_BOOL);
	register_vararg_method("flow_step", M_FLOW_STEP, GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY);
	register_vararg_method("flow_get_near_buf", M_FLOW_GET_NEAR_BUF, GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	register_vararg_method("flow_get_far_buf", M_FLOW_GET_FAR_BUF, GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	register_vararg_method("flow_get_light_buf", M_FLOW_GET_LIGHT_BUF, GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	register_vararg_method("flow_get_px", M_FLOW_GET_PX, GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	register_vararg_method("flow_get_py", M_FLOW_GET_PY, GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	register_vararg_method("flow_get_pz", M_FLOW_GET_PZ, GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	register_vararg_method("flow_get_fx", M_FLOW_GET_FX, GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	register_vararg_method("flow_get_fz", M_FLOW_GET_FZ, GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	register_vararg_method("flow_get_s", M_FLOW_GET_S, GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	register_vararg_method("flow_get_spd", M_FLOW_GET_SPD, GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	register_vararg_method("flow_get_is_loop", M_FLOW_GET_IS_LOOP, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	register_vararg_method("flow_get_near_indices", M_FLOW_GET_NEAR_INDICES, GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY);
	register_vararg_method("flow_get_wrapped_indices", M_FLOW_GET_WRAPPED_INDICES, GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY);
	register_vararg_method("flow_get_telemetry", M_FLOW_GET_TELEMETRY, GDEXTENSION_VARIANT_TYPE_VECTOR4);
	register_vararg_method("flow_reset_telemetry", M_FLOW_RESET_TELEMETRY, GDEXTENSION_VARIANT_TYPE_BOOL);
	register_vararg_method("ambient_init", M_AMBIENT_INIT, GDEXTENSION_VARIANT_TYPE_BOOL);
	register_vararg_method("ambient_step", M_AMBIENT_STEP, GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY);
	register_vararg_method("ambient_get_buf", M_AMBIENT_GET_BUF, GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	register_vararg_method("nearest_on_seg_parts", M_NEAREST_ON_SEG_PARTS, GDEXTENSION_VARIANT_TYPE_VECTOR4);
	register_vararg_method("self_sweep_hit", M_SELF_SWEEP_HIT, GDEXTENSION_VARIANT_TYPE_BOOL);
	register_vararg_method("blades_near_swept", M_BLADES_NEAR_SWEPT, GDEXTENSION_VARIANT_TYPE_BOOL);
	register_vararg_method("los_blocked_2d", M_LOS_BLOCKED_2D, GDEXTENSION_VARIANT_TYPE_BOOL);
	register_vararg_method("solve_move_aabb", M_SOLVE_MOVE_AABB, GDEXTENSION_VARIANT_TYPE_VECTOR3);
	register_vararg_method("bake_rooftop_sky_pano", M_BAKE_SKY_PANO, GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	register_vararg_method("weld_mesh_indices", M_WELD_MESH_INDICES, GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY);
	register_vararg_method("flow_set_lod_distances", M_FLOW_SET_LOD_DISTS, GDEXTENSION_VARIANT_TYPE_BOOL);
}

static void deinitialize_turn_native(void * /*p_userdata*/, GDExtensionInitializationLevel p_level) {
	if (p_level != GDEXTENSION_INITIALIZATION_SCENE) return;
	g_api.unreg_class(g_api.library, &g_api.sn_TurnNative);
}

} // namespace

extern "C" GDExtensionBool TURN_EXPORT turn_native_library_init(
		GDExtensionInterfaceGetProcAddress p_get_proc_address,
		GDExtensionClassLibraryPtr p_library,
		GDExtensionInitialization *r_initialization) {
	g_api.library = p_library;
	auto load = [&](const char *n) -> void * {
		return reinterpret_cast<void *>(p_get_proc_address(n));
	};
	g_api.mem_alloc2 = reinterpret_cast<GDExtensionInterfaceMemAlloc2>(load("mem_alloc2"));
	g_api.mem_realloc2 = reinterpret_cast<GDExtensionInterfaceMemRealloc2>(load("mem_realloc2"));
	g_api.mem_free2 = reinterpret_cast<GDExtensionInterfaceMemFree2>(load("mem_free2"));

	g_api.sn_new_latin1 = reinterpret_cast<GDExtensionInterfaceStringNameNewWithLatin1Chars>(load("string_name_new_with_latin1_chars"));
	g_api.variant_get_type = reinterpret_cast<GDExtensionInterfaceVariantGetType>(load("variant_get_type"));
	g_api.variant_destroy = reinterpret_cast<GDExtensionInterfaceVariantDestroy>(load("variant_destroy"));
	g_api.get_var_from_type = reinterpret_cast<GDExtensionInterfaceGetVariantFromTypeConstructor>(load("get_variant_from_type_constructor"));
	g_api.get_type_from_var = reinterpret_cast<GDExtensionInterfaceGetVariantToTypeConstructor>(load("get_variant_to_type_constructor"));
	g_api.get_internal_ptr = reinterpret_cast<GDExtensionInterfaceGetVariantGetInternalPtrFunc>(load("variant_get_ptr_internal_getter"));
	g_api.get_ptr_ctor = reinterpret_cast<GDExtensionInterfaceVariantGetPtrConstructor>(load("variant_get_ptr_constructor"));
	g_api.get_ptr_dtor = reinterpret_cast<GDExtensionInterfaceVariantGetPtrDestructor>(load("variant_get_ptr_destructor"));
	g_api.get_builtin_method = reinterpret_cast<GDExtensionInterfaceVariantGetPtrBuiltinMethod>(load("variant_get_ptr_builtin_method"));

	g_api.p_u8_idx = reinterpret_cast<GDExtensionInterfacePackedByteArrayOperatorIndex>(load("packed_byte_array_operator_index"));
	g_api.p_u8_idx_c = reinterpret_cast<GDExtensionInterfacePackedByteArrayOperatorIndexConst>(load("packed_byte_array_operator_index_const"));
	g_api.p_i32_idx = reinterpret_cast<GDExtensionInterfacePackedInt32ArrayOperatorIndex>(load("packed_int32_array_operator_index"));
	g_api.p_i32_idx_c = reinterpret_cast<GDExtensionInterfacePackedInt32ArrayOperatorIndexConst>(load("packed_int32_array_operator_index_const"));
	g_api.p_f32_idx = reinterpret_cast<GDExtensionInterfacePackedFloat32ArrayOperatorIndex>(load("packed_float32_array_operator_index"));
	g_api.p_f32_idx_c = reinterpret_cast<GDExtensionInterfacePackedFloat32ArrayOperatorIndexConst>(load("packed_float32_array_operator_index_const"));
	g_api.p_v3_idx_c = reinterpret_cast<GDExtensionInterfacePackedVector3ArrayOperatorIndexConst>(load("packed_vector3_array_operator_index_const"));

	g_api.construct_obj3 = reinterpret_cast<GDExtensionInterfaceClassdbConstructObject3>(load("classdb_construct_object3"));
	g_api.obj_set_inst = reinterpret_cast<GDExtensionInterfaceObjectSetInstance>(load("object_set_instance"));
	g_api.reg_class6 = reinterpret_cast<GDExtensionInterfaceClassdbRegisterExtensionClass6>(load("classdb_register_extension_class6"));
	g_api.unreg_class = reinterpret_cast<GDExtensionInterfaceClassdbUnregisterExtensionClass>(load("classdb_unregister_extension_class"));
	g_api.reg_method = reinterpret_cast<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(load("classdb_register_extension_class_method"));

	OpaqueBytes8 sn_size{}, sn_resize{};
	g_api.sn_new_latin1(&sn_size, "size", 1);
	g_api.sn_new_latin1(&sn_resize, "resize", 1);

	g_api.ctor_u8 = g_api.get_ptr_ctor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, 0);
	g_api.dtor_u8 = g_api.get_ptr_dtor(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	g_api.size_u8 = g_api.get_builtin_method(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, &sn_size, 3173160232LL);
	g_api.resize_u8 = g_api.get_builtin_method(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, &sn_resize, 848867239LL);

	g_api.ctor_i32 = g_api.get_ptr_ctor(GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY, 0);
	g_api.dtor_i32 = g_api.get_ptr_dtor(GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY);
	g_api.size_i32 = g_api.get_builtin_method(GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY, &sn_size, 3173160232LL);
	g_api.resize_i32 = g_api.get_builtin_method(GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY, &sn_resize, 848867239LL);

	g_api.ctor_f32 = g_api.get_ptr_ctor(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY, 0);
	g_api.dtor_f32 = g_api.get_ptr_dtor(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	g_api.size_f32 = g_api.get_builtin_method(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY, &sn_size, 3173160232LL);
	g_api.resize_f32 = g_api.get_builtin_method(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY, &sn_resize, 848867239LL);

	g_api.size_v3 = g_api.get_builtin_method(GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR3_ARRAY, &sn_size, 3173160232LL);

	g_api.var_from_bool = g_api.get_var_from_type(GDEXTENSION_VARIANT_TYPE_BOOL);
	g_api.var_from_int = g_api.get_var_from_type(GDEXTENSION_VARIANT_TYPE_INT);
	g_api.var_from_float = g_api.get_var_from_type(GDEXTENSION_VARIANT_TYPE_FLOAT);
	g_api.var_from_v3 = g_api.get_var_from_type(GDEXTENSION_VARIANT_TYPE_VECTOR3);
	g_api.var_from_v4 = g_api.get_var_from_type(GDEXTENSION_VARIANT_TYPE_VECTOR4);
	g_api.var_from_u8 = g_api.get_var_from_type(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	g_api.var_from_i32 = g_api.get_var_from_type(GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY);
	g_api.var_from_f32 = g_api.get_var_from_type(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	g_api.to_u8 = g_api.get_type_from_var(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	g_api.to_i32 = g_api.get_type_from_var(GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY);
	g_api.to_f32 = g_api.get_type_from_var(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);

	g_api.ptr_bool = g_api.get_internal_ptr(GDEXTENSION_VARIANT_TYPE_BOOL);
	g_api.ptr_int = g_api.get_internal_ptr(GDEXTENSION_VARIANT_TYPE_INT);
	g_api.ptr_float = g_api.get_internal_ptr(GDEXTENSION_VARIANT_TYPE_FLOAT);
	g_api.ptr_v3 = g_api.get_internal_ptr(GDEXTENSION_VARIANT_TYPE_VECTOR3);
	g_api.ptr_u8 = g_api.get_internal_ptr(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
	g_api.ptr_i32 = g_api.get_internal_ptr(GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY);
	g_api.ptr_f32 = g_api.get_internal_ptr(GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY);
	g_api.ptr_v3arr = g_api.get_internal_ptr(GDEXTENSION_VARIANT_TYPE_PACKED_VECTOR3_ARRAY);

	r_initialization->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	r_initialization->userdata = nullptr;
	r_initialization->initialize = initialize_turn_native;
	r_initialization->deinitialize = deinitialize_turn_native;
	return 1;
}
