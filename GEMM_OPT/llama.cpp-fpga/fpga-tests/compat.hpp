#include <type_traits>
#include <algorithm>
namespace std {
template<class A,class B> constexpr bool is_same_v=is_same<A,B>::value;
template<class T> constexpr const T& clamp(const T& a,const T& l,const T& h) { return a<l ? l : h<a ? h : a; }
}
