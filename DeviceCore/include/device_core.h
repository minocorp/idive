#ifndef DEVICE_CORE_H
#define DEVICE_CORE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct Phone Phone;
typedef struct Host Host;

typedef struct {
    uint8_t *start;
    size_t count;
} Bytes;

void dc_bytes_free(Bytes bytes);

Host *dc_host_new(void);
Bytes dc_host_advertisement(const Host *host);
int32_t dc_host_accept(Host *host, int32_t socket, Bytes *record);
void dc_host_free(Host *host);

Phone *dc_phone_new(void);
int32_t dc_find_port(const Phone *phone, uint16_t *port);
int32_t dc_connect(const Phone *phone, uint16_t port, const uint8_t *pairing, size_t count);
void dc_disconnect(const Phone *phone);
void dc_interrupt(const Phone *phone);

int32_t dc_support_is_active(const Phone *phone, bool *active);
int32_t dc_support_ticket_request(const Phone *phone, const char *directory, Bytes *request);
int32_t dc_support_install(const Phone *phone, const char *directory, const uint8_t *ticket, size_t count);

int32_t dc_screen(const Phone *phone, Bytes *png);
int32_t dc_touch(const Phone *phone, double from_x, double from_y, double to_x, double to_y, uint32_t milliseconds);
int32_t dc_press(const Phone *phone, uint16_t key, bool with_command);
int32_t dc_paste(const Phone *phone, const char *words);
int32_t dc_apps(const Phone *phone, Bytes *json);
int32_t dc_open(const Phone *phone, const char *bundle_id, const char *url);

#endif
