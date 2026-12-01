#ifndef SENSORS_H
#define SENSORS_H
#include <stdint.h>

typedef enum {
    SENSOR_NO_SAMPLE,
    SENSOR_SAMPLE_READY,
    SENSOR_FAULT
} SensorReadStatus;

void Sensors_Init(void);
SensorReadStatus Sensors_Read(uint16_t values[9]);
extern volatile uint8_t adc_error;
extern volatile uint32_t adc_blocks;
#endif
