// GZH_PORT: stand-in for the BYTEmark CPU benchmark (Libraries/Source/Benchmark is not
// part of the source release). The game uses the scores only to pick a default detail
// level; any phone or PC that runs this port is far faster than the 2003 reference
// machines, so the stand-in reports scores above every built-in profile.
#pragma once
inline void RunBenchmark(int, char**, float* floatIndex, float* intIndex, float* memIndex)
{
	if (floatIndex) *floatIndex = 10.0f;
	if (intIndex) *intIndex = 10.0f;
	if (memIndex) *memIndex = 10.0f;
}
