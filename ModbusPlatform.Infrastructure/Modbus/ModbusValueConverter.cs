using System;
using ModbusPlatform.Domain.Entities;
using ModbusPlatform.Domain.Enums;

namespace ModbusPlatform.Infrastructure.Modbus
{
    public static class ModbusValueConverter
    {
        public static object Convert(ushort[] registers, ModbusDataPoint dp)
        {
            if (registers == null || registers.Length == 0) return null;

            switch (dp.DataType)
            {
                case ModbusDataType.Bool:
                    return GetBit(registers[0], dp.BitOffset);

                case ModbusDataType.UInt16:
                    return ApplyScale(ReadUInt16(registers[0], dp.ByteOrder), dp);

                case ModbusDataType.Int16:
                    return ApplyScale(unchecked((short)ReadUInt16(registers[0], dp.ByteOrder)), dp);

                case ModbusDataType.UInt32:
                    return ApplyScale(ReadUInt32(registers, 0, dp.ByteOrder), dp);

                case ModbusDataType.Int32:
                    return ApplyScale(unchecked((int)ReadUInt32(registers, 0, dp.ByteOrder)), dp);

                case ModbusDataType.Float:
                    return ApplyScale(
                        BitConverter.Int32BitsToSingle(unchecked((int)ReadUInt32(registers, 0, dp.ByteOrder))),
                        dp);

                case ModbusDataType.Double:
                    return ApplyScale(ReadDouble(registers, dp.ByteOrder), dp);

                default:
                    return registers[0];
            }
        }

        private static bool GetBit(ushort reg, int bitOffset)
        {
            if (bitOffset < 0 || bitOffset > 15) bitOffset = 0;
            return ((reg >> bitOffset) & 1) == 1;
        }

        private static double ApplyScale(double raw, ModbusDataPoint dp)
        {
            return raw * dp.Scale + dp.Offset;
        }

        private static ushort ReadUInt16(ushort reg, ModbusByteOrder order)
        {
            switch (order)
            {
                case ModbusByteOrder.BigEndian:
                    return reg;
                case ModbusByteOrder.BigEndianByteSwap:
                    return SwapBytes(reg);
                case ModbusByteOrder.LittleEndian:
                    return SwapBytes(reg);
                case ModbusByteOrder.LittleEndianByteSwap:
                    return reg;
                default:
                    return reg;
            }
        }

        private static uint ReadUInt32(ushort[] registers, int offset, ModbusByteOrder order)
        {
            if (registers.Length < offset + 2)
                throw new InvalidOperationException("32-bit value requires 2 registers.");

            switch (order)
            {
                case ModbusByteOrder.BigEndian:
                    return ((uint)registers[offset] << 16) | registers[offset + 1];

                case ModbusByteOrder.BigEndianByteSwap:
                    return ((uint)SwapBytes(registers[offset]) << 16) | SwapBytes(registers[offset + 1]);

                case ModbusByteOrder.LittleEndian:
                    return ((uint)registers[offset + 1] << 16) | registers[offset];

                case ModbusByteOrder.LittleEndianByteSwap:
                    return ((uint)SwapBytes(registers[offset + 1]) << 16) | SwapBytes(registers[offset]);

                default:
                    return ((uint)registers[offset] << 16) | registers[offset + 1];
            }
        }

        private static double ReadDouble(ushort[] registers, ModbusByteOrder order)
        {
            if (registers.Length < 4)
                throw new InvalidOperationException("Double value requires 4 registers.");

            var high = ReadUInt32(registers, 0, order);
            var low = ReadUInt32(registers, 2, order);
            var bits = ((ulong)high << 32) | low;

            return BitConverter.Int64BitsToDouble(unchecked((long)bits));
        }

        private static ushort SwapBytes(ushort value)
        {
            return (ushort)((value >> 8) | (value << 8));
        }
    }
}
