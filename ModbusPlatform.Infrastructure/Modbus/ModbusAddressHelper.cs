using ModbusPlatform.Domain.Enums;

namespace ModbusPlatform.Infrastructure.Modbus
{
    public static class ModbusAddressHelper
    {
        /// <summary>
        /// 将界面/表格中的 AMS 地址（40001 起）转换为 Modbus 协议 PDU 偏移（0 起）。
        /// 小于 40001 的已有手动点位保持原值不变。
        /// </summary>
        public static ushort ToProtocolAddress(ModbusRegisterType type, ushort address)
        {
            switch (type)
            {
                case ModbusRegisterType.HoldingRegister:
                    return address >= 40001 ? (ushort)(address - 40001) : address;

                case ModbusRegisterType.InputRegister:
                    return address >= 30001 && address <= 39999 ? (ushort)(address - 30001) : address;

                default:
                    return address;
            }
        }
    }
}
