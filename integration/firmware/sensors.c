#include "stm32f4xx.h"
#include "sensors.h"
#include "config.h"
#include "timebase.h"

#define SENSOR_COUNT 9U
#define SCANS_PER_BLOCK (SENSOR_SCAN_HZ * SENSOR_PERIOD_MS / 1000U)
#define BLOCK_VALUES (SENSOR_COUNT * SCANS_PER_BLOCK)
#define DMA_ERROR_FLAGS (DMA_LISR_TEIF0 | DMA_LISR_DMEIF0 | DMA_LISR_FEIF0)
#define DMA_BLOCK_FLAGS (DMA_LISR_HTIF0 | DMA_LISR_TCIF0)

static volatile uint16_t dma_values[2U * BLOCK_VALUES];
static volatile uint16_t latest[SENSOR_COUNT];
static volatile uint8_t ready;
static volatile uint32_t last_block_ms;
volatile uint8_t adc_error;
volatile uint32_t adc_blocks;

static void Sensor_GPIO_Init(void)
{
    GPIO_InitTypeDef gpio;

    RCC_AHB1PeriphClockCmd(RCC_AHB1Periph_GPIOA |
                           RCC_AHB1Periph_GPIOB |
                           RCC_AHB1Periph_GPIOC, ENABLE);

    GPIO_StructInit(&gpio);
    gpio.GPIO_Mode = GPIO_Mode_AN;
    gpio.GPIO_PuPd = GPIO_PuPd_NOPULL;
    gpio.GPIO_Pin = GPIO_Pin_0 | GPIO_Pin_1 | GPIO_Pin_4;
    GPIO_Init(GPIOA, &gpio);
    gpio.GPIO_Pin = GPIO_Pin_0 | GPIO_Pin_1;
    GPIO_Init(GPIOB, &gpio);
    gpio.GPIO_Pin = GPIO_Pin_0 | GPIO_Pin_1 | GPIO_Pin_2 | GPIO_Pin_3;
    GPIO_Init(GPIOC, &gpio);
}

static void Sensor_TIM3_Init(void)
{
    TIM_TimeBaseInitTypeDef timer;

    RCC_APB1PeriphClockCmd(RCC_APB1Periph_TIM3, ENABLE);
    TIM_TimeBaseStructInit(&timer);
    /* APB1 divider 1: 16 MHz / 16 / 100 = 10 kHz. */
    timer.TIM_Prescaler = 16U - 1U;
    timer.TIM_Period = 1000000U / SENSOR_SCAN_HZ - 1U;
    TIM_TimeBaseInit(TIM3, &timer);
    TIM_SelectOutputTrigger(TIM3, TIM_TRGOSource_Update);
}

static void Sensor_DMA_Init(void)
{
    DMA_InitTypeDef dma;
    NVIC_InitTypeDef irq;

    RCC_AHB1PeriphClockCmd(RCC_AHB1Periph_DMA2, ENABLE);
    DMA_StructInit(&dma);
    dma.DMA_Channel = DMA_Channel_0;
    dma.DMA_PeripheralBaseAddr = (uint32_t)(uintptr_t)&ADC1->DR;
    dma.DMA_Memory0BaseAddr = (uint32_t)(uintptr_t)dma_values;
    dma.DMA_DIR = DMA_DIR_PeripheralToMemory;
    dma.DMA_BufferSize = 2U * BLOCK_VALUES;
    dma.DMA_PeripheralInc = DMA_PeripheralInc_Disable;
    dma.DMA_MemoryInc = DMA_MemoryInc_Enable;
    dma.DMA_PeripheralDataSize = DMA_PeripheralDataSize_HalfWord;
    dma.DMA_MemoryDataSize = DMA_MemoryDataSize_HalfWord;
    dma.DMA_Mode = DMA_Mode_Circular;
    dma.DMA_Priority = DMA_Priority_High;
    DMA_Init(DMA2_Stream0, &dma);

    DMA2->LIFCR = DMA_ERROR_FLAGS | DMA_BLOCK_FLAGS;
    DMA_ITConfig(DMA2_Stream0, DMA_IT_HT | DMA_IT_TC | DMA_IT_TE | DMA_IT_DME, ENABLE);
    irq.NVIC_IRQChannel = DMA2_Stream0_IRQn;
    irq.NVIC_IRQChannelPreemptionPriority = 1U;
    irq.NVIC_IRQChannelSubPriority = 1U;
    irq.NVIC_IRQChannelCmd = ENABLE;
    NVIC_Init(&irq);
    DMA_Cmd(DMA2_Stream0, ENABLE);
}

static void Sensor_ADC1_Init(void)
{
    static const uint8_t channels[SENSOR_COUNT] = {ADC_Channel_0, ADC_Channel_1,
        ADC_Channel_4, ADC_Channel_8, ADC_Channel_11, ADC_Channel_10,
        ADC_Channel_9, ADC_Channel_12, ADC_Channel_13};
    ADC_CommonInitTypeDef common;
    ADC_InitTypeDef adc;
    uint8_t i;

    RCC_APB2PeriphClockCmd(RCC_APB2Periph_ADC1, ENABLE);
    ADC_CommonStructInit(&common);
    common.ADC_Prescaler = ADC_Prescaler_Div2;
    ADC_CommonInit(&common);

    ADC_StructInit(&adc);
    adc.ADC_Resolution = ADC_Resolution_12b;
    adc.ADC_ScanConvMode = ENABLE;
    adc.ADC_ContinuousConvMode = DISABLE;
    adc.ADC_ExternalTrigConvEdge = ADC_ExternalTrigConvEdge_Rising;
    adc.ADC_ExternalTrigConv = ADC_ExternalTrigConv_T3_TRGO;
    adc.ADC_DataAlign = ADC_DataAlign_Right;
    adc.ADC_NbrOfConversion = SENSOR_COUNT;
    ADC_Init(ADC1, &adc);

    /* ADCCLK 8 MHz: 9 * (56 + 12) cycles = 76.5 us, before trigger latency. */
    for (i = 0U; i < SENSOR_COUNT; ++i) {
        ADC_RegularChannelConfig(ADC1, channels[i], i + 1U, ADC_SampleTime_56Cycles);
    }
    ADC_DMARequestAfterLastTransferCmd(ADC1, ENABLE);
    ADC_DMACmd(ADC1, ENABLE);
    ADC_Cmd(ADC1, ENABLE);
}

void Sensors_Init(void)
{
    Sensor_GPIO_Init();
    Sensor_TIM3_Init();
    Sensor_DMA_Init();
    Sensor_ADC1_Init();
    last_block_ms = Timebase_Now();
    /* The first trigger comes after one timer period, allowing ADC startup. */
    TIM_Cmd(TIM3, ENABLE);
}

static void Sensor_Fault(void)
{
    adc_error = 1U;
    TIM_Cmd(TIM3, DISABLE);
}

void DMA2_Stream0_IRQHandler(void)
{
    uint32_t flags = DMA2->LISR & (DMA_ERROR_FLAGS | DMA_BLOCK_FLAGS);
    uint32_t block = flags & DMA_BLOCK_FLAGS;
    uint32_t offset;
    uint8_t i;

    DMA2->LIFCR = flags;
    if (flags & DMA_ERROR_FLAGS) {
        Sensor_Fault();
        return;
    }
    if (adc_error || block == 0U || block == DMA_BLOCK_FLAGS) return;

    /* Publish the last full scan of the completed half, away from active writes. */
    offset = (block == DMA_LISR_HTIF0 ? BLOCK_VALUES : 2U * BLOCK_VALUES)
             - SENSOR_COUNT;
    for (i = 0U; i < SENSOR_COUNT; ++i) latest[i] = dma_values[offset + i];
    last_block_ms = Timebase_Now();
    ++adc_blocks;
    ready = 1U;
}

SensorReadStatus Sensors_Read(uint16_t values[9])
{
    uint32_t last = last_block_ms;
    uint32_t primask;
    SensorReadStatus result = SENSOR_NO_SAMPLE;
    uint8_t i;

    if (adc_error) return SENSOR_FAULT;
    if (!ready && !(ADC1->SR & ADC_SR_OVR) &&
        Timebase_Now() - last < SENSOR_TIMEOUT_MS) return SENSOR_NO_SAMPLE;

    primask = __get_PRIMASK();
    __disable_irq();
    if (!adc_error && ((ADC1->SR & ADC_SR_OVR) ||
                       Timebase_Now() - last_block_ms >= SENSOR_TIMEOUT_MS)) {
        Sensor_Fault();
    }
    if (adc_error) {
        result = SENSOR_FAULT;
    } else if (ready) {
        for (i = 0U; i < SENSOR_COUNT; ++i) values[i] = latest[i];
        ready = 0U;
        result = SENSOR_SAMPLE_READY;
    }
    __set_PRIMASK(primask);
    return result;
}
