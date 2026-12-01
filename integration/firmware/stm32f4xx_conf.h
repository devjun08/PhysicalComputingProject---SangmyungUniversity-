
#ifndef INTEGRATION_STM32F4XX_CONF_H
#define INTEGRATION_STM32F4XX_CONF_H

#include "stm32f4xx_adc.h"
#include "stm32f4xx_dma.h"
#include "stm32f4xx_gpio.h"
#include "stm32f4xx_rcc.h"
#include "stm32f4xx_tim.h"
#include "stm32f4xx_usart.h"

/* External interrupt support */
#include "stm32f4xx_exti.h"
#include "stm32f4xx_syscfg.h"

/* NVIC configuration */
#include "misc.h"

#define assert_param(expr) ((void)0)

#endif
