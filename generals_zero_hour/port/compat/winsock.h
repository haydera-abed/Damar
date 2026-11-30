// GZH_PORT: Winsock -> BSD sockets.
#pragma once
#include "win32_compat.h"
#ifndef _WIN32
#include <sys/socket.h>
#include <sys/ioctl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <netdb.h>
// getaddrinfo flag that collides with the game's AttitudeType enum
#undef AI_PASSIVE
#include <errno.h>
typedef int SOCKET;
#define INVALID_SOCKET (-1)
#define SOCKET_ERROR (-1)
#define closesocket close
#define ioctlsocket ioctl
#define WSAGetLastError() (errno)
#define WSAEWOULDBLOCK EWOULDBLOCK
#define WSAEINPROGRESS EINPROGRESS
#define WSAEALREADY EALREADY
#define WSAECONNREFUSED ECONNREFUSED
#define WSAECONNRESET ECONNRESET
#define WSAEISCONN EISCONN
#define WSAEINVAL EINVAL
#define WSAEADDRINUSE EADDRINUSE
#define WSAENOTCONN ENOTCONN
#define WSAEMSGSIZE EMSGSIZE
#define WSAETIMEDOUT ETIMEDOUT
typedef struct WSAData { WORD wVersion, wHighVersion; char szDescription[257], szSystemStatus[129]; } WSADATA, *LPWSADATA;
inline int WSAStartup(WORD, WSADATA* d) { if (d) { d->wVersion = d->wHighVersion = 0x0202; } return 0; }
inline int WSACleanup() { return 0; }
typedef struct sockaddr SOCKADDR;
typedef struct sockaddr_in SOCKADDR_IN;
typedef struct hostent HOSTENT;
typedef struct in_addr IN_ADDR;
// MSVC in_addr union access
#define S_un_b_unused
#ifndef S_addr
#define S_addr s_addr
#endif
#endif
