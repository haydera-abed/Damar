#pragma once
#include <sys/time.h>
struct _timeb { time_t time; unsigned short millitm; short timezone, dstflag; };
#define timeb _timeb
inline void _ftime(struct _timeb* t){ struct timeval tv; gettimeofday(&tv,0); t->time=tv.tv_sec; t->millitm=(unsigned short)(tv.tv_usec/1000); t->timezone=0; t->dstflag=0; }
#define ftime _ftime
